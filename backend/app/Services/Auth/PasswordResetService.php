<?php

namespace App\Services\Auth;

use App\Mail\PasswordResetCode;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;

/** Forgotten password: a short-lived, single-use code sent to the account's email address. */
class PasswordResetService
{
    public const MINUTES = 15;

    /** Wrong codes accepted before the code dies. */
    private const MAX_TRIES = 5;

    private const CODES_PER_HOUR = 4;

    private const CODES_PER_DAY = 8;

    /** False until the mail service key is set on the server. */
    public function isAvailable(): bool
    {
        return config('mail.default') !== 'log' || ! app()->isProduction();
    }

    /** Sends a code when the address belongs to an account. The caller answers the same either way. */
    public function sendCode(string $email): void
    {
        $user = User::findByEmail($email);
        // Administration accounts are recovered from the control center only.
        if (! $user || $user->isStaff() || $user->isSuperAdmin()) {
            return;
        }

        $key = 'password-reset:send:' . $user->id;
        if (RateLimiter::tooManyAttempts("$key:minute", 1)
            || RateLimiter::tooManyAttempts("$key:hour", self::CODES_PER_HOUR)
            || RateLimiter::tooManyAttempts("$key:day", self::CODES_PER_DAY)) {
            return;
        }
        RateLimiter::hit("$key:minute", 60);
        RateLimiter::hit("$key:hour", 3600);
        RateLimiter::hit("$key:day", 86400);

        $code = str_pad((string) random_int(0, 999999), 6, '0', STR_PAD_LEFT);
        DB::table('password_reset_tokens')->updateOrInsert(
            ['email' => $user->email],
            ['token' => $this->hash($user, $code), 'created_at' => now()],
        );
        RateLimiter::clear($this->triesKey($user));

        Mail::to($user->email)->send(new PasswordResetCode($user->name, $code));
    }

    /** Changes the password and signs out every device. False when the code is wrong or too old. */
    public function reset(string $email, string $code, string $password): bool
    {
        $user = User::findByEmail($email);
        if (! $user || $user->isStaff() || $user->isSuperAdmin()) {
            return false;
        }

        // Counted before the check, so parallel guesses cannot slip past the limit.
        if (RateLimiter::hit($this->triesKey($user), self::MINUTES * 60) > self::MAX_TRIES) {
            return false;
        }

        $changed = DB::transaction(function () use ($user, $code, $password) {
            $used = DB::table('password_reset_tokens')
                ->where('email', $user->email)
                ->where('token', $this->hash($user, $code))
                ->where('created_at', '>=', now()->subMinutes(self::MINUTES))
                ->delete();
            if ($used === 0) {
                return false;
            }

            $user->forceFill(['password' => Hash::make($password), 'remember_token' => Str::random(60)])->save();
            $user->tokens()->delete();

            return true;
        });

        if ($changed) {
            RateLimiter::clear($this->triesKey($user));
            RateLimiter::clear('login:account:' . Str::lower($user->email));
        }

        return $changed;
    }

    /** Keyed with the application key: a leaked table does not reveal the 6 digits. */
    private function hash(User $user, string $code): string
    {
        return hash_hmac('sha256', $user->id . '|' . $code, (string) config('app.key'));
    }

    private function triesKey(User $user): string
    {
        return 'password-reset:tries:' . $user->id;
    }
}
