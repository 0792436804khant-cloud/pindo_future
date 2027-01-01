<?php

namespace App\Services\Cohorts;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Services\CacheManagerService;
use App\Services\NotificationService;
use Illuminate\Support\Facades\DB;

/**
 * Tells a student in time that a paid subscription must be renewed: one class left, the last class,
 * classes used up, three days and one day before the end, and at the end. Free cohorts have nothing to renew.
 */
class RenewalNoticeService
{
    public const ENDING = 'ending';
    public const LAST_DAY = 'last_day';
    public const ENDED = 'ended';
    public const SESSIONS_USED = 'sessions_used';
    public const LIBRARY_ENDED = 'library_ended';

    private const DAYS_BEFORE_END = 3;

    /** Someone whose subscription ended this recently and was never told is still told. */
    private const DAYS_AFTER_END = 30;

    /** The last class is announced when it begins; this one follows when it is over. */
    private const HOURS_AFTER_LAST_CLASS = 3;

    /** Hours of the day (Algiers) in which a phone may ring for a renewal. */
    private const DAY_STARTS = 8;
    private const DAY_ENDS = 21;

    public function __construct(
        private readonly NotificationService $notifications,
        private readonly CacheManagerService $cache,
    ) {}

    /** Called each time a class is taken from the quota. */
    public function sessionCounted(CohortMember $member): void
    {
        $quota = (int) $member->sessions_quota;
        $left = $quota - (int) $member->sessions_attended;
        $cohort = $member->cohort;
        if ($quota <= 0 || $left > 1 || ($left === 1 && $quota === 1) || ! $cohort) {
            return;
        }
        $renews = $this->renews($cohort);
        if ($left === 1) {
            if ($renews) {
                $this->send($member, AppNotification::TYPE_SUBSCRIPTION_LOW, 'بقيت لك حصة واحدة في اشتراكك',
                    "بقيت لك حصة واحدة في فوج «{$cohort->name}». جدد اشتراكك لتواصل دون انقطاع.");
            }

            return;
        }

        $this->send($member, AppNotification::TYPE_SUBSCRIPTION_QUOTA_REACHED, 'وصلت إلى الحصة الأخيرة في اشتراكك',
            "هذه هي الحصة الأخيرة ({$member->sessions_attended}/{$quota}) في فوج «{$cohort->name}»."
            .($renews ? ' يرجى تجديد اشتراكك قبل الحصة القادمة.' : ''));
    }

    /** Called when a missed class is taken; with none left, sendDue() tells it. */
    public function absenceCounted(CohortMember $member): void
    {
        if ((int) $member->sessions_quota - (int) $member->sessions_attended === 1) {
            $this->sessionCounted($member);
        }
    }

    /** Remembers that these subscriptions or libraries just ended; told by the next sendDue(). */
    public function queue(string $kind, iterable $members): void
    {
        $now = now();
        $rows = [];
        foreach ($members as $member) {
            $rows[] = [
                'cohort_member_id' => $member->id, 'kind' => $kind, 'cycle' => $this->cycle($kind, $member),
                'created_at' => $now, 'updated_at' => $now,
            ];
        }
        foreach (array_chunk($rows, 500) as $chunk) {
            DB::table('subscription_notices')->insertOrIgnore($chunk);
        }
    }

    /** Finds who must be told now and tells them. Safe to run as often as wanted. */
    public function sendDue(): int
    {
        $this->queue(self::ENDING, CohortMember::where('status', 'active')
            ->whereBetween('ends_at', [now()->addDay(), now()->addDays(self::DAYS_BEFORE_END)])->get());
        $this->queue(self::LAST_DAY, CohortMember::where('status', 'active')
            ->whereBetween('ends_at', [now(), now()->addDay()])->get());
        // Also those that ended before these notices existed, or that were closed in another way.
        $this->queue(self::ENDED, CohortMember::where('status', 'suspended')
            ->whereBetween('ends_at', [now()->subDays(self::DAYS_AFTER_END), now()])->get());
        $this->queue(self::SESSIONS_USED, CohortMember::where('status', 'active')
            ->where('live_access', true)
            ->where('sessions_quota', '>', 0)
            ->whereColumn('sessions_attended', '>=', 'sessions_quota')
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()))
            ->whereNotExists(fn ($q) => $q->from('session_quota_uses')
                ->whereColumn('session_quota_uses.cohort_id', 'cohort_members.cohort_id')
                ->whereColumn('session_quota_uses.student_id', 'cohort_members.student_id')
                ->where('session_quota_uses.absent', false)
                ->where('session_quota_uses.created_at', '>', now()->subHours(self::HOURS_AFTER_LAST_CLASS)))
            ->get());

        $hour = (int) now()->timezone(config('notifications.display_timezone', 'Africa/Algiers'))->format('G');
        if ($hour < self::DAY_STARTS || $hour >= self::DAY_ENDS) {
            return 0;
        }

        $sent = 0;
        foreach (DB::table('subscription_notices')->whereNull('sent_at')->orderBy('id')->get() as $notice) {
            $sent += $this->settle($notice) ? 1 : 0;
        }

        return $sent;
    }

    private function settle(object $notice): bool
    {
        $member = CohortMember::with('cohort.teacher:id,teacher_id')->find($notice->cohort_member_id);
        $cohort = $member?->cohort;
        if (! $cohort || ! $this->stillTrue($notice, $member) || ! $this->renews($cohort)) {
            // Renewed meanwhile, or nothing to pay any more: this cycle needs no word.
            DB::table('subscription_notices')->where('id', $notice->id)->update(['sent_at' => now()]);

            return false;
        }
        if ($this->receiptUnderReview($member)) {
            return false; // told later only if the receipt is refused
        }

        return DB::transaction(function () use ($notice, $member, $cohort) {
            // Two runs at the same moment: only one of them gets the row.
            if (DB::table('subscription_notices')->where('id', $notice->id)->whereNull('sent_at')->update(['sent_at' => now()]) === 0) {
                return false;
            }
            $day = $member->ends_at ? $this->notifications->formatLocal($member->ends_at, 'Y-m-d') : '';
            [$type, $title, $body] = match ($notice->kind) {
                self::ENDING => [AppNotification::TYPE_SUBSCRIPTION_ENDING, 'اشتراكك ينتهي قريباً',
                    "ينتهي اشتراكك في فوج «{$cohort->name}» يوم {$day}. جدده الآن لتواصل دون انقطاع."],
                self::LAST_DAY => [AppNotification::TYPE_SUBSCRIPTION_ENDING, 'آخر يوم في اشتراكك',
                    "ينتهي اشتراكك في فوج «{$cohort->name}» خلال 24 ساعة. جدده الآن حتى لا تفوتك الحصة القادمة."],
                self::ENDED => [AppNotification::TYPE_SUBSCRIPTION_ENDED, 'انتهى اشتراكك',
                    "انتهى اشتراكك في فوج «{$cohort->name}». جدد الدفع لتعود إلى الفوج."],
                self::SESSIONS_USED => [AppNotification::TYPE_SUBSCRIPTION_SESSIONS_USED, 'نفدت حصص اشتراكك',
                    "استعملت كل حصصك ({$member->sessions_attended}/{$member->sessions_quota}) في فوج «{$cohort->name}». جدد الدفع لتدخل الحصة القادمة."],
                self::LIBRARY_ENDED => [AppNotification::TYPE_SUBSCRIPTION_LIBRARY_ENDED, 'انتهى اشتراكك في المكتبة',
                    "انتهت مدة مكتبة فوج «{$cohort->name}». جدد الدفع لتشاهد التسجيلات من جديد."],
            };
            $this->send($member, $type, $title, $body);

            return true;
        });
    }

    private function stillTrue(object $notice, CohortMember $member): bool
    {
        $active = $member->status === 'active' && ! $member->hasEnded();

        return match ($notice->kind) {
            // Less than a day left: the last-day notice says it.
            self::ENDING => $active && $member->ends_at?->gt(now()->addDay()) && $notice->cycle === $this->cycle($notice->kind, $member),
            self::ENDED => $member->status === 'suspended' && $notice->cycle === $this->cycle($notice->kind, $member),
            self::LIBRARY_ENDED => $active && ! $member->hasLibraryNow(),
            self::SESSIONS_USED => $active && ! $member->hasRemainingQuota() && $notice->cycle === $this->cycle($notice->kind, $member),
            default => $active && $notice->cycle === $this->cycle($notice->kind, $member),
        };
    }

    /** What makes a notice new again after a renewal: another end, or another number of classes. */
    private function cycle(string $kind, CohortMember $member): string
    {
        return (string) match ($kind) {
            self::SESSIONS_USED => $member->sessions_quota.'-'.($member->ends_at?->getTimestamp() ?? 0),
            self::LIBRARY_ENDED => $member->library_ends_at?->getTimestamp() ?? 0,
            default => $member->ends_at?->getTimestamp() ?? 0,
        };
    }

    private function renews(StudyCohort $cohort): bool
    {
        return $cohort->is_active && ! $cohort->isFree();
    }

    private function receiptUnderReview(CohortMember $member): bool
    {
        return Order::where('user_id', $member->student_id)
            ->where('cohort_id', $member->cohort_id)
            ->whereNull('classroom_session_id')
            ->where('status', Order::STATUS_PENDING)
            ->exists();
    }

    private function send(CohortMember $member, string $type, string $title, string $body): void
    {
        $this->notifications->create($member->student_id, $type, $title, $body, [
            'action' => 'renew',
            'cohort_id' => $member->cohort_id,
            'teacher_id' => $member->cohort?->teacher?->teacher_id,
            'sessions_attended' => (int) $member->sessions_attended,
            'sessions_quota' => (int) $member->sessions_quota,
        ]);
        $this->cache->invalidateStudent((int) $member->student_id);
    }
}
