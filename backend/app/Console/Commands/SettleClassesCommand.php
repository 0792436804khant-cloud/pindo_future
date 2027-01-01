<?php

namespace App\Console\Commands;

use App\Services\Cohorts\ClassSettlementService;
use Illuminate\Console\Command;

class SettleClassesCommand extends Command
{
    protected $signature = 'pindo:settle-classes';

    protected $description = 'Count finished classes in the quota of absent students, or give them back when the teacher did not teach';

    public function handle(ClassSettlementService $classes): int
    {
        $this->info("{$classes->settleDue()} classes settled.");

        return Command::SUCCESS;
    }
}
