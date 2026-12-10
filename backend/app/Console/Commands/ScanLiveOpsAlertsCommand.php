<?php

namespace App\Console\Commands;

use App\Services\Admin\LiveOpsService;
use Illuminate\Console\Command;

class ScanLiveOpsAlertsCommand extends Command
{
    protected $signature = 'pindo:scan-live-alerts';

    protected $description = 'Raise Live Ops alerts: classes that did not start, low attendance.';

    public function handle(LiveOpsService $liveOps): int
    {
        $raised = $liveOps->scan();
        $this->info("Live Ops alerts raised: {$raised}");

        return self::SUCCESS;
    }
}
