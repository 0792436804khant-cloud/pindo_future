<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Models\User;
use App\Services\AccountDeletionService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\View\View;

/**
 * Public account deletion page (Google Play "delete account" URL): explains the in-app option
 * and lets a user who no longer has the app delete the account with their email and password.
 */
class AccountDeletionController extends Controller
{
    private const MAX_ATTEMPTS = 5;

    public function show(): View
    {
        return view('site.account-delete');
    }

    public function destroy(Request $request, AccountDeletionService $deletion): RedirectResponse|View
    {
        $data = $request->validate([
            'email' => ['required', 'string', 'email', 'max:255'],
            'password' => ['required', 'string', 'max:255'],
            'confirm' => ['accepted'],
        ], [
            'email.required' => 'أدخل البريد الإلكتروني للحساب.',
            'email.email' => 'البريد الإلكتروني غير صالح.',
            'password.required' => 'أدخل كلمة المرور.',
            'confirm.accepted' => 'يجب تأكيد أن الحذف نهائي.',
        ]);

        $key = 'account-delete:'.strtolower($data['email']).'|'.$request->ip();
        if (RateLimiter::tooManyAttempts($key, self::MAX_ATTEMPTS)) {
            $minutes = (int) ceil(RateLimiter::availableIn($key) / 60);

            return back()->withInput($request->only('email'))
                ->withErrors(['email' => "محاولات كثيرة. أعد المحاولة بعد {$minutes} دقيقة."]);
        }

        $user = User::where('email', $data['email'])->first();
        if (! $user || ! Hash::check($data['password'], $user->password)) {
            RateLimiter::hit($key, 15 * 60);

            return back()->withInput($request->only('email'))
                ->withErrors(['email' => 'البريد الإلكتروني أو كلمة المرور غير صحيحة.']);
        }

        if (! $deletion->canSelfDelete($user)) {
            return back()->withInput($request->only('email'))
                ->withErrors(['email' => 'لا يمكن حذف حسابات الإدارة من هذه الصفحة.']);
        }

        RateLimiter::clear($key);
        $deletion->delete($user);

        return view('site.account-delete', ['deleted' => true]);
    }
}
