<?php

namespace App\Services\Cohorts;

use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Services\Admin\AdminActionException;
use Illuminate\Support\Carbon;

/**
 * Changes what an approved order opened: more days or sessions when the student lost time, or the
 * unused part taken away when the money was given back. Must run inside a transaction.
 */
class SubscriptionAdjuster
{
    /** @return Carbon the new end date */
    public function extend(Order $order, int $days, int $sessions = 0): Carbon
    {
        if ($order->package_type === Order::PRODUCT_EXTRA_SESSION) {
            throw new AdminActionException('الحصة الإضافية لها موعد واحد، فلا يُعوَّض وقتها بالأيام. أرجع مالها، أو أضف حصة من صفحة التلميذ.');
        }
        if ($order->cohort_id === null) {
            $enrollment = Enrollment::where('user_id', $order->user_id)->where('course_id', $order->course_id)->lockForUpdate()->first()
                ?? throw new AdminActionException('التلميذ غير مسجل في هذه الدورة.');
            $endsAt = $this->later($enrollment->ends_at, $days);
            $enrollment->update(['status' => Enrollment::STATUS_ACTIVE, 'ends_at' => $endsAt]);

            return $endsAt;
        }

        [$cohort, $member] = $this->locked($order);
        if (! $member || $member->status === 'pending') {
            throw new AdminActionException('التلميذ ليس عضواً في هذا الفوج.');
        }
        if ($member->status !== 'active' && $cohort->members()->where('status', 'active')->count() >= $cohort->max_students) {
            throw new AdminActionException('الفوج ممتلئ، فلا يمكن إعادة فتح الاشتراك. يزيد الأستاذ عدد المقاعد ثم تعيد المحاولة.');
        }
        $pricing = $order->pricing_snapshot ?? [];
        $live = (bool) ($pricing['live_access'] ?? $member->live_access);
        $library = (bool) ($pricing['library_access'] ?? $member->library_access);
        if ($sessions > 0 && ! $live) {
            throw new AdminActionException('اشترى التلميذ المكتبة فقط، فلا حصص تُضاف. عوّضه بالأيام.');
        }

        $member->ends_at = $this->later($member->ends_at, $days);
        if ($library && $member->library_ends_at !== null) {
            $member->library_ends_at = $this->later($member->library_ends_at, $days);
        }
        if ($member->status !== 'active') {
            // Ended or cancelled meanwhile: what this order bought opens again.
            $member->library_access = $member->library_access || $library;
            $member->live_access = $member->live_access || $live;
        }
        $member->sessions_quota = (int) $member->sessions_quota + $sessions;
        $member->last_session_number = (int) $member->last_session_number + $sessions;
        $member->status = 'active';
        $member->save();
        $cohort->recalculateEnrolledCount();

        return $member->ends_at;
    }

    /** Closes the part of the order that was not used; time paid for with other receipts stays. */
    public function takeBack(Order $order): void
    {
        // Access to an extra session comes from the order itself, which is not `completed` any more.
        if ($order->package_type === Order::PRODUCT_EXTRA_SESSION) {
            return;
        }
        $others = Order::where('user_id', $order->user_id)->whereKeyNot($order->id)
            ->where('status', Order::STATUS_COMPLETED)
            ->where('package_type', '!=', Order::PRODUCT_EXTRA_SESSION)
            ->where($order->cohort_id ? 'cohort_id' : 'course_id', $order->cohort_id ?? $order->course_id)
            ->where('subscription_ends_at', '>', now())
            ->get();

        if ($order->cohort_id === null) {
            $enrollment = Enrollment::where('user_id', $order->user_id)->where('course_id', $order->course_id)->lockForUpdate()->first();
            if ($enrollment) {
                $endsAt = $this->withoutUnused($order, $enrollment->ends_at);
                $enrollment->update($others->isEmpty() || $endsAt->isPast()
                    ? ['status' => Enrollment::STATUS_CANCELLED, 'ends_at' => now()]
                    : ['ends_at' => $endsAt]);
            }

            return;
        }

        [$cohort, $member] = $this->locked($order);
        if (! $member) {
            return;
        }
        $attended = max(0, (int) $member->sessions_attended);
        $endsAt = $this->withoutUnused($order, $member->ends_at);
        if ($others->isEmpty() || $endsAt->isPast()) {
            $member->fill(['status' => 'cancelled', 'live_access' => false, 'library_access' => false, 'library_ends_at' => null,
                'sessions_quota' => $attended, 'ends_at' => now()]);
        } else {
            $sold = fn (string $access) => $others->contains(fn (Order $o) => (bool) ($o->pricing_snapshot[$access] ?? true));
            $sessions = ($order->pricing_snapshot['live_access'] ?? false) ? (int) ($order->pricing_snapshot['included_sessions_count'] ?? 0) : 0;
            $member->fill([
                'ends_at' => $endsAt,
                'live_access' => $member->live_access && $sold('live_access'),
                'library_access' => $member->library_access && $sold('library_access'),
                'sessions_quota' => max($attended, (int) $member->sessions_quota - $sessions),
            ]);
        }
        $member->save();
        $cohort->recalculateEnrolledCount();
    }

    /** @return array{0: StudyCohort, 1: ?CohortMember} */
    private function locked(Order $order): array
    {
        $cohort = StudyCohort::whereKey($order->cohort_id)->lockForUpdate()->first()
            ?? throw new AdminActionException('الفوج المرتبط بهذا الوصل حُذف.');

        return [$cohort, CohortMember::where('cohort_id', $cohort->id)->where('student_id', $order->user_id)->lockForUpdate()->first()];
    }

    private function later(?Carbon $endsAt, int $days): Carbon
    {
        return ($endsAt?->isFuture() ? $endsAt : now())->copy()->addDays($days);
    }

    /** The end date without the days this order still had in front of it. */
    private function withoutUnused(Order $order, ?Carbon $endsAt): Carbon
    {
        $orderEnds = $order->subscription_ends_at;
        if ($endsAt === null || $orderEnds === null) {
            return now()->subSecond();
        }
        $starts = $orderEnds->copy()->subDays(SubscriptionActivator::DAYS + $order->credited_days);
        $unused = max(0, $starts->max(now())->diffInSeconds($orderEnds, false));

        return $endsAt->copy()->subSeconds((int) $unused);
    }
}
