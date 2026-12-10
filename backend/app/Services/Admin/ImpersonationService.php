<?php

namespace App\Services\Admin;

use App\Models\ImpersonationSession;
use App\Models\User;
use Illuminate\Support\Str;
use Laravel\Sanctum\PersonalAccessToken;

/**
 * View-only impersonation for support: the staff member gets a one-time code, the web app trades
 * it for a 15-minute Sanctum token with the single ability `impersonation:read`. Every write
 * request made with such a token is refused (BlockImpersonatedWrites) and the app shows a banner.
 */
class ImpersonationService
{
    public const ABILITY = 'impersonation:read';

    public function __construct(private readonly AuditLogger $audit) {}

    /** @return array{code: string, session: ImpersonationSession, url: string} */
    public function start(User $target, string $reason, User $actor): array
    {
        $reason = TeacherReviewService::requireReason($reason, 10);
        if ($target->isSuperAdmin() || $target->isStaff()) {
            throw new AdminActionException('لا يمكن الدخول بصفة حساب إداري.', 403);
        }
        if ($target->id === $actor->id) {
            throw new AdminActionException('لا يمكنك الدخول بصفة حسابك.', 403);
        }

        $code = Str::random(48);
        $session = ImpersonationSession::create([
            'admin_id' => $actor->id,
            'user_id' => $target->id,
            'reason' => $reason,
            'code_hash' => hash('sha256', $code),
            'expires_at' => now()->addMinutes(ImpersonationSession::DURATION_MINUTES),
        ]);

        $this->audit->log('user.impersonation_started', $target, after: ['impersonation_id' => $session->id], reason: $reason, permission: 'users.impersonate', actor: $actor);

        return ['code' => $code, 'session' => $session, 'url' => url('/app/?impersonate=' . $code)];
    }

    /**
     * Trades the one-time code for a read-only token (once, before it expires).
     *
     * @return array{token: string, user: User, expires_at: string, admin_name: string}
     */
    public function exchange(string $code): array
    {
        $session = ImpersonationSession::where('code_hash', hash('sha256', $code))->first();
        if (! $session || $session->exchanged_at !== null || ! $session->isActive()) {
            throw new AdminActionException('رمز الدخول غير صالح أو منتهي.', 403);
        }

        $user = $session->user;
        $token = $user->createToken('impersonation-' . $session->id, [self::ABILITY], $session->expires_at);
        $session->update(['exchanged_at' => now(), 'token_id' => $token->accessToken->id]);

        return [
            'token' => $token->plainTextToken,
            'user' => $user,
            'expires_at' => $session->expires_at->toIso8601String(),
            'admin_name' => (string) $session->admin?->name,
        ];
    }

    public function end(ImpersonationSession $session, ?User $actor = null): void
    {
        if ($session->ended_at !== null) {
            return;
        }
        $session->update(['ended_at' => now()]);
        if ($session->token_id) {
            PersonalAccessToken::whereKey($session->token_id)->delete();
        }
        $this->audit->log('user.impersonation_ended', $session->user, after: ['impersonation_id' => $session->id], permission: 'users.impersonate', actor: $actor ?? $session->admin);
    }

    public static function isImpersonationToken(mixed $token): bool
    {
        return $token instanceof PersonalAccessToken
            && in_array(self::ABILITY, (array) $token->abilities, true);
    }
}
