<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\DatabaseBackupService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use Symfony\Component\HttpFoundation\BinaryFileResponse;
use Throwable;
use UnitEnum;

/** Daily database backups: list, take one now, download a copy to keep off Railway. */
class DatabaseBackups extends Page
{
    protected string $view = 'filament.pages.database-backups';

    protected static ?string $slug = 'backups';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedCircleStack;

    protected static string | UnitEnum | null $navigationGroup = 'الأمان والإعدادات';

    protected static ?string $navigationLabel = 'النسخ الاحتياطية';

    protected static ?string $title = 'النسخ الاحتياطية لقاعدة البيانات';

    protected static ?int $navigationSort = 5;

    public static function canAccess(): bool
    {
        // Backups hold every account and payment: super admin only.
        return AdminGate::allows('settings.manage');
    }

    /** @return list<array{name: string, size: string, created_at: string}> */
    public function getBackups(): array
    {
        return array_map(fn (array $b) => [
            'name' => $b['name'],
            'size' => $b['size'] >= 1048576 ? number_format($b['size'] / 1048576, 1) . ' MB' : number_format($b['size'] / 1024) . ' KB',
            'created_at' => $b['created_at']->timezone('Africa/Algiers')->format('Y-m-d H:i'),
        ], app(DatabaseBackupService::class)->list());
    }

    protected function getHeaderActions(): array
    {
        return [
            Action::make('backupNow')
                ->label('خذ نسخة الآن')
                ->icon(Heroicon::OutlinedArrowPath)
                ->requiresConfirmation()
                ->modalDescription('تُنسخ قاعدة البيانات كاملة الآن. قد يستغرق ذلك بضع ثوانٍ.')
                ->action(fn () => $this->backupNow()),
        ];
    }

    public function backupNow(): void
    {
        abort_unless(static::canAccess(), 403);

        try {
            $result = app(DatabaseBackupService::class)->create();
        } catch (Throwable $e) {
            report($e);
            Notification::make()->title('تعذّر أخذ النسخة الاحتياطية')->body($e->getMessage())->danger()->send();

            return;
        }

        app(AuditLogger::class)->log('backups.created', after: ['file' => $result['name']], permission: 'settings.manage');
        Notification::make()->title('تم أخذ نسخة احتياطية')->body($result['name'])->success()->send();
    }

    public function download(string $name): ?BinaryFileResponse
    {
        abort_unless(static::canAccess(), 403);

        $path = app(DatabaseBackupService::class)->find($name);
        if ($path === null) {
            Notification::make()->title('الملف غير موجود')->danger()->send();

            return null;
        }

        app(AuditLogger::class)->log('backups.downloaded', after: ['file' => $name], permission: 'settings.manage');

        return response()->download($path, $name, ['Content-Type' => 'application/gzip']);
    }
}
