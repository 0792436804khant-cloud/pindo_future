<?php

namespace App\Console\Commands;

use App\Services\Admin\DatabaseBackupService;
use Illuminate\Console\Command;

/**
 * Restores a backup made by pindo:backup-database. Every table in the backup is emptied and
 * refilled, so this asks for confirmation. Run `php artisan migrate` first on a new database.
 */
class RestoreBackupCommand extends Command
{
    protected $signature = 'pindo:restore-backup {file : Backup name in the backups folder, or a full path} {--force : Do not ask for confirmation}';

    protected $description = 'Replace the database content with a backup';

    public function handle(DatabaseBackupService $backups): int
    {
        $file = (string) $this->argument('file');
        $path = $backups->find($file) ?? (is_file($file) ? $file : null);
        if ($path === null) {
            $this->error("Backup not found: {$file}");

            return self::FAILURE;
        }

        if (! $this->option('force') && ! $this->confirm("This replaces ALL current data with {$file}. Continue?")) {
            return self::FAILURE;
        }

        $restored = $backups->restore($path);
        $this->info(sprintf('Restored %d rows in %d tables.', array_sum($restored), count($restored)));

        return self::SUCCESS;
    }
}
