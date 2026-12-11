<?php

namespace App\Console\Commands;

use App\Services\Admin\DatabaseBackupService;
use Illuminate\Console\Command;
use Throwable;

/** Daily database backup kept on the storage volume (the last 7 are kept). */
class BackupDatabaseCommand extends Command
{
    protected $signature = 'pindo:backup-database {--if-due : Only when the newest backup is older than 20 hours}';

    protected $description = 'Back up the whole database to the storage volume';

    public function handle(DatabaseBackupService $backups): int
    {
        if ($this->option('if-due') && ! $backups->isDue()) {
            $this->line('A recent backup already exists.');

            return self::SUCCESS;
        }

        try {
            $result = $backups->create();
        } catch (Throwable $e) {
            report($e);
            $this->error('Backup failed: ' . $e->getMessage());

            return self::FAILURE;
        }

        $this->info(sprintf('Backup %s written (%s KB, %d rows).', $result['name'], number_format($result['size'] / 1024), array_sum($result['tables'])));

        return self::SUCCESS;
    }
}
