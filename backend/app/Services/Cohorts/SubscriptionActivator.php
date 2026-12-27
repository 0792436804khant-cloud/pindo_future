<?php

namespace App\Services\Cohorts;

use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Services\Admin\AdminActionException;
use Illuminate\Support\Carbon;

/**
 * Opens or extends a student's subscription: with an approved receipt, or an accepted request to a
 * free offer. Must run inside a transaction with the cohort's row locked.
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
        // Free live sessions have no limit, and buying something else does not add one.
        $unlimited = $hadLive && $member->hasUnlimitedSessions();
        $newQuota = $unlimited ? 0 : $previousQuota + ($pricing['live_access'] ? $cycleSessions : 0);

        $member->status = 'active';
        $member->package_type = $pricing['package_type'];
        $member->price_paid_dzd = $pricing['gross_amount'];
        // Access follows what was bought. Live sessions paid for earlier can still be used up.
        $member->live_access = $pricing['live_access'] || ($hadLive && ($unlimited || $previousQuota > $attended));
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

    /**
     * Opens a free offer after the teacher accepted the request. There is nothing to renew: classes
     * are not counted and it lasts as long as the agreement with the administration. What the
     * student paid for in the same cohort is not touched.
     */
    public function grantFree(StudyCohort $cohort, int $studentId, string $package): CohortMember
    {
        $live = $package !== StudyCohort::PACKAGE_LIBRARY_ONLY;
        $library = $package !== StudyCohort::PACKAGE_LIVE_ONLY;
        $member = CohortMember::where('cohort_id', $cohort->id)->where('student_id', $studentId)->lockForUpdate()->first()
            ?? new CohortMember(['cohort_id' => $cohort->id, 'student_id' => $studentId]);

        if (! $member->exists || $member->status !== 'active' || $member->hasEnded()) {
            $member->fill([
                'status' => 'active', 'price_paid_dzd' => 0, 'package_type' => $package,
                'live_access' => $live, 'library_access' => $library,
                'library_access_since' => $library ? now() : null, 'library_ends_at' => null,
                'sessions_quota' => 0, 'sessions_attended' => 0,
                'first_session_number' => 1, 'last_session_number' => null,
                'joined_at' => $member->joined_at ?? now(),
                'ends_at' => $cohort->free_until?->copy()->endOfDay(),
            ]);
        } else {
            if ($library && ! $member->hasLibraryNow()) {
                $member->fill(['library_access' => true, 'library_access_since' => now()]);
            }
            $member->library_ends_at = $library ? null : $member->library_ends_at;
            if ($live) {
                $member->fill(['live_access' => true, 'sessions_quota' => 0]);
            }
            $member->package_type = match (true) {
                $member->live_access && $member->library_access => StudyCohort::PACKAGE_FULL_BUNDLE,
                (bool) $member->live_access => StudyCohort::PACKAGE_LIVE_ONLY,
                default => StudyCohort::PACKAGE_LIBRARY_ONLY,
            };
        }
        $member->save();
        $cohort->recalculateEnrolledCount();

        return $member;
    }

    /** Whether taking this free offer again would give the student something they do not have now. */
    public function bringsSomethingNew(CohortMember $member, array $pricing): bool
    {
        return $member->hasEnded()
            || ($pricing['live_access'] && (! $member->live_access || ! $member->hasRemainingQuota()))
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
