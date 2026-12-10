<?php

namespace App\Filament\Concerns;

use App\Services\Admin\AdminActionException;
use Filament\Notifications\Notification;
use Throwable;

/** Runs a service action from a Filament button and reports the result in Arabic. */
final class RunsAdminActions
{
    public static function run(callable $action, string $success): bool
    {
        try {
            $action();
        } catch (AdminActionException $e) {
            Notification::make()->title($e->getMessage())->danger()->send();

            return false;
        } catch (Throwable $e) {
            report($e);
            Notification::make()->title('تعذر تنفيذ العملية')->body($e->getMessage())->danger()->send();

            return false;
        }

        Notification::make()->title($success)->success()->send();

        return true;
    }
}
