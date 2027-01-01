<?php

namespace App\Console\Commands;

use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Services\Cohorts\RenewalNoticeService;
use Illuminate\Console\Command;

class ExpireSubscriptionsCommand extends Command
{
    /**
     * The name and signature of the console command.
     *
     * @var string
     */
    protected $signature = 'pindo:expire-subscriptions';

    /**
     * The console command description.
     *
     * @var string
     */
    protected $description = 'Automatically expire lapsed cohort and course subscriptions, and tell students when to renew';

    /**
     * Execute the console command.
     */
    public function handle(RenewalNoticeService $renewals): int
    {
        $now = now();

        // 1. Expire lapsed cohort memberships
        $lapsed = fn () => CohortMember::where('status', 'active')
            ->whereNotNull('ends_at')
            ->where('ends_at', '<=', $now);
        $renewals->queue(RenewalNoticeService::ENDED, $lapsed()->get());
        $expiredCohortsCount = $lapsed()->update(['status' => 'suspended']);

        // A library that was not renewed with the live sessions ends on its own date.
        $lapsedLibraries = fn () => CohortMember::where('library_access', true)
            ->whereNotNull('library_ends_at')
            ->where('library_ends_at', '<=', $now);
        $renewals->queue(RenewalNoticeService::LIBRARY_ENDED, $lapsedLibraries()->where('status', 'active')->get());
        $lapsedLibraries()->update(['library_access' => false, 'library_ends_at' => null]);

        // 2. Expire lapsed course enrollments
        $expiredEnrollmentsCount = Enrollment::where('status', 'active')
            ->whereNotNull('ends_at')
            ->where('ends_at', '<=', $now)
            ->update(['status' => 'cancelled']);

        $told = $renewals->sendDue();

        $total = $expiredCohortsCount + $expiredEnrollmentsCount;

        $this->info("Successfully audited and expired {$total} subscriptions ({$expiredCohortsCount} cohorts, {$expiredEnrollmentsCount} courses). {$told} renewal notices sent.");

        return Command::SUCCESS;
    }
}
