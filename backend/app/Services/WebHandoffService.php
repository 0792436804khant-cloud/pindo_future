<?php

namespace App\Services;

use App\Models\User;
use App\Models\WebHandoffCode;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Signs a mobile user into the web app with a short-lived, single-use code, carrying what the
 * user was about to do there (e.g. subscribe to a given cohort and package).
 */
class WebHandoffService
{
    public const TTL_MINUTES = 5;

    /** Roles that may continue on the web (payments are made by students and parents). */
    public const ALLOWED_ROLES = [\App\Models\Role::STUDENT, \App\Models\Role::PARENT];

    public function canHandOff(User $user): bool
    {
        return in_array($user->role, self::ALLOWED_ROLES, true) && ! $user->isSuspended();
    }

    /** @param array<string, mixed> $intent */
    public function create(User $user, array $intent): string
    {
        // Unused codes of this user are no longer needed.
        WebHandoffCode::where('user_id', $user->id)->whereNull('used_at')->delete();

        $code = Str::random(48);
        WebHandoffCode::create([
            'user_id' => $user->id,
            'code_hash' => hash('sha256', $code),
            'intent' => $intent,
            'expires_at' => now()->addMinutes(self::TTL_MINUTES),
        ]);

        return $code;
    }

    /**
     * Consumes the code: returns the user, a fresh web token and the intent, or null when the code
     * is unknown, used or expired.
     *
     * @return array{user: User, token: string, intent: array<string, mixed>}|null
     */
    public function exchange(string $code): ?array
    {
        return DB::transaction(function () use ($code) {
            $row = WebHandoffCode::where('code_hash', hash('sha256', $code))->lockForUpdate()->first();
            if (! $row || $row->used_at !== null || $row->expires_at->isPast()) {
                return null;
            }

            $row->update(['used_at' => now()]);
            $user = $row->user;
            if (! $user || ! $this->canHandOff($user)) {
                return null;
            }

            return [
                'user' => $user,
                'token' => $user->createToken('web-handoff')->plainTextToken,
                'intent' => $row->intent ?? [],
            ];
        });
    }
}
