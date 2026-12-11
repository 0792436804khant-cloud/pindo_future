<?php

namespace App\Console\Commands;

use App\Services\MediaCleanupService;
use Illuminate\Console\Command;

/**
 * Lists uploads that nothing in the database points to anymore, plus abandoned chunked video
 * uploads. With --delete (after confirmation) removes them. Files younger than 48 hours are
 * never touched.
 */
class CleanLeftOverFilesCommand extends Command
{
    protected $signature = 'pindo:clean-left-over-files {--delete : Remove them after confirmation (otherwise only list)} {--force : Skip the confirmation}';

    protected $description = 'Find or remove uploaded files left behind by deleted cohorts, sessions and accounts';

    public function handle(MediaCleanupService $cleanup): int
    {
        $report = $cleanup->leftOverReport();
        $this->line(sprintf('%d left-over files (%.1f MB), %d abandoned uploads.', count($report['files']), $report['bytes'] / 1048576, count($report['folders'])));
        foreach (array_slice($report['files'], 0, 50) as $file) {
            $this->line('  ' . $file['path']);
        }

        if (! $this->option('delete') || ($report['files'] === [] && $report['folders'] === [])) {
            return self::SUCCESS;
        }
        if (! $this->option('force') && ! $this->confirm('Delete them permanently?')) {
            return self::FAILURE;
        }

        $removed = $cleanup->removeLeftOvers();
        $this->info(sprintf('Removed %d files (%.1f MB) and %d abandoned uploads.', $removed['files'], $removed['bytes'] / 1048576, $removed['folders']));

        return self::SUCCESS;
    }
}
