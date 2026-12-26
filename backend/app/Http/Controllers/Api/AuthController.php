<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Auth\LoginRequest;
use App\Http\Requests\Auth\RegisterRequest;
use App\Http\Resources\UserResource;
use App\Models\Role;
use App\Models\User;
use App\Services\AccountDeletionService;
use App\Services\GuardianLinkService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;
use Illuminate\Support\Facades\DB;
use App\Services\Institutions\InstitutionService;

class AuthController extends Controller
{
    /**
     * Handle user registration.
     */
    public function register(RegisterRequest $request): JsonResponse
    {
        $validated = $request->validated();

        $student = null;
        if ($validated['role'] === Role::PARENT) {
            $studentIdentifier = trim($validated['student_id'] ?? '');
            if (empty($studentIdentifier)) {
                throw ValidationException::withMessages([
                    'student_id' => ['Student ID is strictly required to create a parent account.'],
                ]);
            }

            $student = app(GuardianLinkService::class)->studentByCode($studentIdentifier);

            if (! $student) {
                throw ValidationException::withMessages([
                    'student_id' => [GuardianLinkService::INVALID_CODE_MESSAGE],
                ]);
            }
        }

        $levels = null;
        $years = null;
        $subjects = null;
        if ($validated['role'] === Role::TEACHER) {
            $levels = is_array($validated['teaching_levels'] ?? null)
                ? $validated['teaching_levels']
                : (isset($validated['teaching_levels']) ? array_values(array_filter(array_map('trim', explode(',', (string) $validated['teaching_levels'])))) : []);
            $years = is_array($validated['teaching_years'] ?? null)
                ? $validated['teaching_years']
                : (isset($validated['teaching_years']) ? array_values(array_filter(array_map('trim', explode(',', (string) $validated['teaching_years'])))) : []);
            $subjects = is_array($validated['teaching_subjects'] ?? null)
                ? $validated['teaching_subjects']
                : (isset($validated['teaching_subjects']) ? array_values(array_filter(array_map('trim', explode(',', (string) $validated['teaching_subjects'])))) : []);
        }

        $isInstitution = $validated['role'] === Role::INSTITUTION;
        if ($isInstitution) {
            DB::beginTransaction();
        }

        $user = User::create([
            'name' => $validated['name'],
            'email' => $validated['email'],
            'phone' => ! empty($validated['phone']) ? trim($validated['phone']) : null,
            'password' => Hash::make($validated['password']),
            'role' => $validated['role'],
            'teacher_id' => $validated['teacher_id'] ?? null,
            'teaching_levels' => $levels,
            'teaching_years' => $years,
            'teaching_subjects' => $subjects,
            'wilaya' => $validated['wilaya'] ?? null,
            'academic_level' => $validated['academic_level'] ?? null,
            'stream' => $validated['stream'] ?? null,
        ]);

        // Automatically link parent to child if registering as parent
        if ($user->role === Role::PARENT && $student) {
            app(GuardianLinkService::class)->link($user, $student, $validated['relationship'] ?? null);
        }

        // Synchronize Role model
        $role = Role::where('name', $validated['role'])->first();
        if ($role) {
            $user->roles()->syncWithoutDetaching([$role->id]);
        }

        // A language school / academy account comes with its institution, waiting for the owner's
        // ID card and the administration's review.
        if ($isInstitution) {
            try {
                app(InstitutionService::class)->createForOwner($user, $validated);
                DB::commit();
            } catch (\Throwable $e) {
                DB::rollBack();
                throw $e;
            }
        }

        $deviceName = $validated['device_name'] ?? 'Flutter Mobile Client';
        $token = $user->createToken($deviceName)->plainTextToken;

        return response()->json([
            'status' => 'success',
            'message' => 'User registered successfully.',
            'user' => new UserResource($user->load('roles.permissions')),
            'token' => $token,
        ], 201);
    }

    /**
     * Handle user login.
     */
    public function login(LoginRequest $request): JsonResponse
    {
        $validated = $request->validated();

        $throttleKey = Str::transliterate(Str::lower($validated['email']) . '|' . $request->ip());

        // Slower guessing spread over many addresses, or over many accounts, is stopped as well. The
        // limits are high enough for a whole class behind one mobile-network address.
        $accountKey = 'login:account:' . Str::lower($validated['email']);
        $addressKey = 'login:address:' . $request->ip();
        $blocked = collect([$throttleKey => 5, $accountKey => 30, $addressKey => 100])
            ->filter(fn (int $max, string $key) => RateLimiter::tooManyAttempts($key, $max));

        if ($blocked->isNotEmpty()) {
            $seconds = $blocked->keys()->max(fn (string $key) => RateLimiter::availableIn($key));
            return response()->json([
                'status' => 'error',
                'message' => "Too many failed login attempts. For account security, access is temporarily locked. Try again in {$seconds} seconds.",
                'retry_after' => $seconds,
            ], 429);
        }

        $user = User::where('email', $validated['email'])->first();

        if (! $user || ! Hash::check($validated['password'], $user->password)) {
            RateLimiter::hit($throttleKey, 60);
            RateLimiter::hit($accountKey, 900);
            RateLimiter::hit($addressKey, 600);
            $remaining = RateLimiter::remaining($throttleKey, 5);
            return response()->json([
                'status' => 'error',
                'message' => "The provided credentials do not match our records. {$remaining} attempts remaining before security lockout.",
                'errors' => [
                    'email' => ['The provided credentials do not match our records.'],
                ],
                'attempts_remaining' => $remaining,
            ], 422);
        }

        if ($user->isSuspended()) {
            return response()->json([
                'status' => 'error',
                'message' => 'تم تجميد هذا الحساب من طرف إدارة المنصة. تواصل مع الدعم لمعرفة التفاصيل.',
                'account_suspended' => true,
            ], 403);
        }

        if ($user->isStaff()) {
            // Staff accounts work only in the web control center (two-factor, audit, scopes).
            return response()->json([
                'status' => 'error',
                'message' => 'حسابات فريق الإدارة تدخل من مركز التحكم على الويب: ' . url('/control'),
            ], 403);
        }

        if ($user->isSuperAdmin() && ! $user->hasTwoFactorEnabled()) {
            // Same rule as the control center: no administration access with a password alone.
            return response()->json([
                'status' => 'error',
                'message' => 'فعّل التحقق بخطوتين أولاً من مركز التحكم على الويب: ' . url('/control'),
                'two_factor_setup_required' => true,
            ], 403);
        }

        if ($user->isSuperAdmin()) {
            $code = (string) $request->input('two_factor_code', '');
            if ($code === '') {
                return response()->json([
                    'status' => 'error',
                    'message' => 'أدخل رمز التحقق بخطوتين من تطبيق المصادقة.',
                    'two_factor_required' => true,
                    'errors' => ['two_factor_code' => ['أدخل رمز التحقق بخطوتين.']],
                ], 422);
            }
            if (! app(\App\Services\Admin\TwoFactorService::class)->check($user, $code)) {
                RateLimiter::hit($throttleKey, 900);

                return response()->json([
                    'status' => 'error',
                    'message' => 'رمز التحقق غير صحيح.',
                    'two_factor_required' => true,
                    'errors' => ['two_factor_code' => ['رمز التحقق غير صحيح.']],
                ], 422);
            }
        }

        RateLimiter::clear($throttleKey);
        RateLimiter::clear($accountKey);

        $deviceName = $validated['device_name'] ?? 'Flutter Mobile Client';
        $token = $user->createToken($deviceName)->plainTextToken;

        return response()->json([
            'status' => 'success',
            'message' => 'Login successful.',
            'user' => new UserResource($user->load('roles.permissions')),
            'token' => $token,
        ]);
    }

    /**
     * Fetch the currently authenticated user's profile and permissions.
     */
    public function me(Request $request): JsonResponse
    {
        $user = $request->user()->load('roles.permissions');

        return response()->json([
            'status' => 'success',
            'user' => new UserResource($user),
        ]);
    }

    /**
     * Log out the user by revoking the current Sanctum access token.
     */
    public function logout(Request $request): JsonResponse
    {
        $request->user()->currentAccessToken()->delete();

        return response()->json([
            'status' => 'success',
            'message' => 'Logged out successfully.',
        ]);
    }

    /**
     * Delete the authenticated user account and all personal data.
     * Compliant with Apple Guideline 5.1.1(v) & Google Play Data Safety policies.
     */
    public function deleteAccount(Request $request, AccountDeletionService $deletion): JsonResponse
    {
        $user = $request->user();

        if (! $deletion->canSelfDelete($user)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Administration accounts cannot be deleted from the app.',
            ], 403);
        }

        $deletion->delete($user);

        return response()->json([
            'status' => 'success',
            'message' => 'Your account and all associated personal data have been permanently deleted.',
        ]);
    }
}
