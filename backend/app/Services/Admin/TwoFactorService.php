<?php

namespace App\Services\Admin;

use App\Models\User;
use Filament\Auth\MultiFactor\App\AppAuthentication;

/**
 * TOTP two-factor authentication (Google Authenticator, Authy...). Set up from the control
 * center profile (Filament's app authentication, mandatory for every admin account); the same
 * secret and hashed recovery codes are checked here for the mobile admin login.
 */
class TwoFactorService
{
    public function __construct(private readonly AuditLogger $audit) {}

    /** A 6-digit code from the authenticator app, or a one-time recovery code (then consumed). */
    public function check(User $user, ?string $code): bool
    {
        $code = trim((string) $code);
        if ($code === '' || ! $user->hasTwoFactorEnabled()) {
            return false;
        }

        $engine = AppAuthentication::make()->recoverable();
        $digits = preg_replace('/\s+/', '', $code);
        if (preg_match('/^\d{6}$/', $digits) && $engine->verifyCode($digits, (string) $user->two_factor_secret)) {
            return true;
        }

        if (! blank($user->two_factor_recovery_codes) && $engine->verifyRecoveryCode($code, $user)) {
            $this->audit->log('security.2fa_recovery_code_used', $user, actor: $user, channel: 'api');

            return true;
        }

        return false;
    }

    /** Super admin only: removes a staff member's two-factor setup (lost phone). */
    public function reset(User $user, User $actor, string $reason): void
    {
        $reason = TeacherReviewService::requireReason($reason);
        if (! $actor->isSuperAdmin()) {
            throw new AdminActionException('إعادة ضبط التحقق بخطوتين صلاحية المدير العام فقط.', 403);
        }
        $user->forceFill([
            'two_factor_secret' => null,
            'two_factor_recovery_codes' => null,
            'two_factor_confirmed_at' => null,
        ])->save();
        $this->audit->log('security.2fa_reset', $user, reason: $reason, permission: 'roles.manage', actor: $actor);
    }
}
