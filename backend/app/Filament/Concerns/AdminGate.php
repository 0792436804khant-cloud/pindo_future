<?php

namespace App\Filament\Concerns;

use App\Models\User;
use Illuminate\Support\Facades\Auth;

/** Permission check for the signed-in control-center account (any of the given permissions). */
final class AdminGate
{
    public static function allows(string ...$permissions): bool
    {
        $user = Auth::user();
        if (! $user instanceof User || ! $user->canAccessAdmin()) {
            return false;
        }
        foreach ($permissions as $permission) {
            if ($user->hasAdminPermission($permission)) {
                return true;
            }
        }

        return false;
    }

    public static function user(): ?User
    {
        $user = Auth::user();

        return $user instanceof User ? $user : null;
    }
}
