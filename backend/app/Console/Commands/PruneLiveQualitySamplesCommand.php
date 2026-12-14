<?php

namespace App\Console\Commands;

use App\Models\LiveQualitySample;
use Illuminate\Console\Command;

/** Run hourly from docker/start.sh (the project has no scheduler process). */
class PruneLiveQualitySamplesCommand extends Command
{
    protected $signature = 'live:prune-quality-samples';

    protected $description = 'Delete live quality samples older than ' . LiveQualitySample::RETENTION_DAYS . ' days';

    public function handle(): int
    {
        $deleted = LiveQualitySample::where('created_at', '<', now()->subDays(LiveQualitySample::RETENTION_DAYS))->delete();
        $this->info("Live quality samples deleted: {$deleted}");

        return self::SUCCESS;
    }
}
