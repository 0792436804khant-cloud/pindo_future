<?php

namespace App\Filament\Concerns;

use App\Models\User;
use Illuminate\Database\Eloquent\Model;

/**
 * Resource authorization from the admin permission catalog: set $viewPermission and
 * $managePermission (null = nobody may create/edit through the standard pages).
 */
trait GuardsWithPermissions
{
    public static function staff(): ?User
    {
        return AdminGate::user();
    }

    public static function allows(string ...$permissions): bool
    {
        return AdminGate::allows(...$permissions);
    }

    public static function canViewAny(): bool
    {
        return AdminGate::allows(static::$viewPermission);
    }

    public static function canView(Model $record): bool
    {
        return AdminGate::allows(static::$viewPermission);
    }

    public static function canCreate(): bool
    {
        return static::$managePermission !== null && AdminGate::allows(static::$managePermission);
    }

    public static function canEdit(Model $record): bool
    {
        return static::$managePermission !== null && AdminGate::allows(static::$managePermission);
    }

    public static function canDelete(Model $record): bool
    {
        return false;
    }

    public static function canDeleteAny(): bool
    {
        return false;
    }
}
