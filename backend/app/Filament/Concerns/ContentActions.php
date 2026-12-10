<?php

namespace App\Filament\Concerns;

use App\Services\Admin\AuditLogger;
use App\Services\CacheManagerService;
use Filament\Actions\Action;
use Filament\Support\Icons\Heroicon;
use Illuminate\Database\Eloquent\Model;

/** Hide / show a piece of content (with a reason in the audit log). */
final class ContentActions
{
    public static function togglePublished(string $permission, string $attribute = 'is_published', string $auditPrefix = 'content'): Action
    {
        return Action::make('togglePublished')
            ->label(fn (Model $record) => $record->getAttribute($attribute) ? 'إخفاء' : 'إظهار')
            ->icon(fn (Model $record) => $record->getAttribute($attribute) ? Heroicon::OutlinedEyeSlash : Heroicon::OutlinedEye)
            ->color(fn (Model $record) => $record->getAttribute($attribute) ? 'warning' : 'success')
            ->visible(fn () => AdminGate::allows($permission))
            ->schema([UserActions::reasonField()])
            ->action(function (Model $record, array $data) use ($attribute, $permission, $auditPrefix) {
                RunsAdminActions::run(function () use ($record, $data, $attribute, $permission, $auditPrefix) {
                    $before = (bool) $record->getAttribute($attribute);
                    $record->forceFill([$attribute => ! $before])->save();
                    if ($teacherId = $record->getAttribute('teacher_id')) {
                        app(CacheManagerService::class)->invalidateTeacher((int) $teacherId);
                    }
                    app(AuditLogger::class)->log(
                        $auditPrefix . ($before ? '.hidden' : '.shown'),
                        $record,
                        [$attribute => $before],
                        [$attribute => ! $before],
                        $data['reason'],
                        $permission,
                    );
                }, 'تم التحديث.');
            });
    }
}
