<?php

namespace App\Filament\Pages\Auth;

use App\Models\StaffKnownDevice;
use App\Models\User;
use App\Services\Admin\AuditLogger;
use Filament\Auth\Http\Responses\Contracts\LoginResponse;
use Filament\Auth\Pages\Login;
use Filament\Facades\Filament;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Validation\ValidationException;

/**
 * Control center login: 5 wrong attempts (password or two-factor code) lock the account from
 * that address for 15 minutes, every sign-in is audited, and a sign-in from a new device is
 * flagged in the audit log and notified to the account.
 */
class ControlLogin extends Login
{
    public const MAX_ATTEMPTS = 5;

    public const LOCK_SECONDS = 900;

    public function authenticate(): ?LoginResponse
    {
        $key = $this->lockKey();
        if (RateLimiter::tooManyAttempts($key, self::MAX_ATTEMPTS)) {
            $minutes = (int) ceil(RateLimiter::availableIn($key) / 60);
            throw ValidationException::withMessages([
                'data.email' => "تم قفل الدخول بعد محاولات فاشلة متكررة. حاول مجدداً بعد {$minutes} دقيقة.",
            ]);
        }

        try {
            $response = parent::authenticate();
        } catch (ValidationException $e) {
            RateLimiter::hit($key, self::LOCK_SECONDS);
            app(AuditLogger::class)->log('security.login_failed', null, after: ['email' => $this->attemptedEmail()], channel: 'panel', actor: null);

            throw $e;
        }

        $user = Filament::auth()->user();
        if ($response !== null && $user instanceof User) {
            RateLimiter::clear($key);
            $this->rememberDevice($user);
        }

        return $response;
    }

    private function rememberDevice(User $user): void
    {
        $request = request();
        $fingerprint = hash('sha256', (string) $request->userAgent() . '|' . $request->ip());
        $device = StaffKnownDevice::where('user_id', $user->id)->where('fingerprint', $fingerprint)->first();
        $isNew = $device === null;

        StaffKnownDevice::updateOrCreate(
            ['user_id' => $user->id, 'fingerprint' => $fingerprint],
            [
                'ip' => $request->ip(),
                'user_agent' => Str::limit((string) $request->userAgent(), 250, ''),
                'first_seen_at' => $device?->first_seen_at ?? now(),
                'last_seen_at' => now(),
            ]
        );

        $audit = app(AuditLogger::class);
        $audit->log($isNew ? 'security.login_new_device' : 'security.login', $user, actor: $user, channel: 'panel');

        if ($isNew && StaffKnownDevice::where('user_id', $user->id)->count() > 1) {
            Log::warning("Control center: {$user->email} signed in from a new device ({$request->ip()}).");
            \App\Models\AppNotification::create([
                'user_id' => $user->id,
                'type' => 'security_new_device',
                'title' => 'تسجيل دخول من جهاز جديد 🔐',
                'body' => 'تم الدخول إلى مركز التحكم من جهاز أو شبكة جديدة (' . $request->ip() . '). إن لم تكن أنت، غيّر كلمة السر فوراً وأبلغ المدير العام.',
            ]);
        }
    }

    private function lockKey(): string
    {
        return 'control-login:' . Str::transliterate(Str::lower($this->attemptedEmail())) . '|' . request()->ip();
    }

    private function attemptedEmail(): string
    {
        return trim((string) ($this->data['email'] ?? ''));
    }
}
