<?php

namespace App\Services\Cohorts;

use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Services\Admin\AdminActionException;
use Illuminate\Support\Carbon;

/**
 * Opens or extends a student's subscription with what was bought: an approved receipt, or a free
 * offer. Must run inside a transaction with the cohort's row locked.
 */
class SubscriptionActivator
{
    public const DAYS = 30;

    /**
     * @param  array  $pricing  the split of the offer (StudyCohort::resolvePackagePricing)
     * @param  bool  $isRenewal  the student was a member when they paid, even if they are not any more
     */
    public function activate(StudyCohort $cohort, int $studentId, array $pricing, bool $isRenewal = false): CohortMember
    {
        $member = CohortMember::where('cohort_id', $cohort->id)->where('student_id', $studentId)->lockForUpdate()->first()
            ?? new CohortMember(['cohort_id' => $cohort->id, 'student_id' => $studentId]);
        $isActive = $member->exists && $member->status === 'active';
        if (! $isActive && $cohort->members()->where('status', 'active')->count() >= $cohort->max_students) {
            throw new AdminActionException('الفوج ممتلئ. يزيد الأستاذ عدد المقاعد ثم تقبل الوصل، أو ارفضه واكتب للتلميذ كيف يسترجع ماله.');
        }

        // A renewal adds to what is left: the days not used yet, and the sessions not attended yet.
        $carries = $isActive || ($member->exists && $isRenewal);
        $previousEnd = $carries && $member->ends_at?->isFuture() ? $member->ends_at : null;
        $endsAt = ($previousEnd ?? now())->copy()->addDays(self::DAYS);

        $hadLive = $carries && $member->live_access;
        $previousQuota = $hadLive ? max(0, (int) $member->sessions_quota) : 0;
        $attended = $hadLive ? max(0, (int) $member->sessions_attended) : 0;
        $cycleSessions = max(1, (int) ($pricing['included_sessions_count'] ?? $cohort->sessionsPerCycle()));
        $newQuota = $previousQuota + ($pricing['live_access'] ? $cycleSessions : 0);

        $member->status = 'active';
        $member->package_type = $pricing['package_type'];
        $member->price_paid_dzd = $pricing['gross_amount'];
        // Access follows what was bought. Live sessions paid for earlier can still be used up.
        $member->live_access = $pricing['live_access'] || ($hadLive && $previousQuota > $attended);
        $this->renewLibrary($member, (bool) $pricing['library_access'], $carries);
        $member->sessions_quota = $newQuota;
        $member->sessions_attended = $attended;
        if ($pricing['live_access']) {
            $member->first_session_number = $previousQuota + 1;
            $member->last_session_number = $newQuota;
        }
        $member->joined_at = $member->joined_at ?? now();
        $member->ends_at = $endsAt;
        $member->save();

        $cohort->recalculateEnrolledCount();

        return $member;
    }

    /** Whether taking this free offer again would give the student something they do not have now. */
    public function bringsSomethingNew(CohortMember $member, array $pricing): bool
    {
        return $member->hasEnded()
            || ($pricing['live_access'] && (! $member->live_access || $member->remainingSessions() === 0))
            || ($pricing['library_access'] && ! $member->hasLibraryNow());
    }

    /** The library stays open for the time it was paid for, also when only live sessions are renewed. */
    private function renewLibrary(CohortMember $member, bool $bought, bool $carries): void
    {
        $paidUntil = $member->library_ends_at ?? $member->ends_at;
        $stillPaid = $carries && $member->library_access && ($paidUntil === null || $paidUntil->isFuture());

        if ($bought) {
            if (! $stillPaid) {
                $member->library_access_since = now();
            }
            $member->library_access = true;
            $member->library_ends_at = null;

            return;
        }

        $member->library_access = $stillPaid;
        $member->library_ends_at = $stillPaid ? Carbon::make($paidUntil) : null;
    }
}
