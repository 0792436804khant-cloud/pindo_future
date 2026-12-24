<?php

namespace App\Console\Commands;

use App\Services\Admin\LiveOpsService;
use App\Services\Streaming\MediaServerAllocator;
use App\Services\Streaming\MediaServerHealth;
use Illuminate\Console\Command;

class ScanLiveOpsAlertsCommand extends Command
{
    protected $signature = 'pindo:scan-live-alerts';

    protected $description = 'Raise Live Ops alerts (classes that did not start, low attendance), check the media servers and free their places.';

    public function handle(LiveOpsService $liveOps, MediaServerHealth $health, MediaServerAllocator $mediaServers): int
    {
        $health->checkAll();
        $mediaServers->releaseFinished();
        $raised = $liveOps->scan();
        $this->info("Live Ops alerts raised: {$raised}");

        return self::SUCCESS;
    }
}
