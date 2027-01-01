<?php

namespace App\Services\Cohorts;

use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\LiveEvent;
use App\Services\CacheManagerService;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Settles a class once it is over. Taught: the absent students use one class of their quota, like
 * those who came. Not taught, because the teacher did not come: nobody loses a class, and those who
 * entered and waited get theirs back.
 */
class ClassSettlementService
{
    /** Less than this and the teacher was not there for the class. */
    public const MIN_TEACHING_MINUTES = 10;

    /** LiveKit tells who left some moments after the class is closed. */
    private const MINUTES_AFTER_END = 10;

    /** A class nobody closed is over this long after its time, unless the teacher is still in it. */
    private const HOURS_AFTER_WINDOW = 2;

    public function __construct(
        private readonly SessionQuotaService $quota,
        private readonly CacheManagerService $cache,
    ) {}

    /** Safe to run as often as wanted. Returns how many classes were settled. */
    public function settleDue(): int
    {
        $this->closeForgotten();

        $due = ClassroomSession::whereNull('quota_outcome')
            ->whereIn('status', [ClassroomSession::STATUS_ENDED, ClassroomSession::STATUS_CANCELLED])
            ->where(fn ($q) => $q->where('ended_at', '<=', now()->subMinutes(self::MINUTES_AFTER_END))
                ->orWhere(fn ($q) => $q->whereNull('ended_at')->where('updated_at', '<=', now()->subMinutes(self::MINUTES_AFTER_END))))
            ->orderBy('id')->limit(200)->pluck('id');
        foreach ($due as $id) {
            try {
                $this->settle($id);
            } catch (\Throwable $e) {
                report($e); // one bad class must not hold back the others
            }
        }

        return $due->count();
    }

    public function settle(int $sessionId): ?string
    {
        $touched = [];
        $session = DB::transaction(function () use ($sessionId, &$touched) {
            $session = ClassroomSession::whereKey($sessionId)->lockForUpdate()->first();
            if (! $session || $session->quota_outcome !== null) {
                return null;
            }
            $outcome = $this->outcomeOf($session);
            if ($session->cohort_id && ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR) === ClassroomSession::CATEGORY_REGULAR) {
                $touched = match ($outcome) {
                    ClassroomSession::OUTCOME_HELD => $this->countAbsences($session),
                    ClassroomSession::OUTCOME_NOT_HELD => $this->quota->giveBack($session),
                    default => [],
                };
            }
            $session->forceFill(['quota_outcome' => $outcome])->save();

            return $session;
        });

        foreach ($touched as $studentId) {
            $this->cache->invalidateStudent($studentId);
        }
        if ($session && $touched !== []) {
            $this->cache->invalidateTeacher((int) $session->user_id);
        }

        return $session?->quota_outcome;
    }

    private function outcomeOf(ClassroomSession $session): string
    {
        if ($session->status === ClassroomSession::STATUS_CANCELLED) {
            return ClassroomSession::OUTCOME_NOT_HELD;
        }
        if ($this->teacherSeconds($session) >= self::MIN_TEACHING_MINUTES * 60) {
            return ClassroomSession::OUTCOME_HELD;
        }

        // Nothing at all was heard about this class (a lesson uploaded to the library, or events that
        // were lost): that does not prove the teacher was absent, so nothing is taken or given back.
        return LiveEvent::where('classroom_session_id', $session->id)->whereNotNull('participant_identity')->exists()
            ? ClassroomSession::OUTCOME_NOT_HELD
            : ClassroomSession::OUTCOME_UNKNOWN;
    }

    private function teacherSeconds(ClassroomSession $session): int
    {
        $row = ClassroomAttendance::where('session_id', $session->session_id)->where('user_id', $session->user_id)->oldest('id')->first();
        if (! $row) {
            return 0;
        }
        // The event of leaving was lost: the teacher stayed until the class was closed.
        $open = $row->left_at === null && $row->joined_at && $session->ended_at?->gt($row->joined_at)
            ? (int) $row->joined_at->diffInSeconds($session->ended_at)
            : 0;

        return max((int) $row->duration_seconds, $open);
    }

    /** @return list<int> the students who were absent */
    private function countAbsences(ClassroomSession $session): array
    {
        $start = collect([$session->started_at, $session->scheduled_at])->filter()->max() ?? $session->created_at;

        $absent = CohortMember::where('cohort_id', $session->cohort_id)
            ->where('live_access', true)
            // A subscription that ended after the class began still covered it.
            ->where(fn ($q) => $q->where('status', 'active')
                ->orWhere(fn ($q) => $q->where('status', 'suspended')->where('ends_at', '<=', now())))
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', $start))
            ->whereNotExists(fn ($q) => $q->from('session_quota_uses')
                ->whereColumn('session_quota_uses.student_id', 'cohort_members.student_id')
                ->where('session_quota_uses.classroom_session_id', $session->id))
            ->orderBy('id')
            ->get()
            ->filter(fn (CohortMember $m) => Carbon::parse($m->live_since ?? $m->joined_at ?? $m->created_at)->lte($start));

        $counted = [];
        foreach ($absent as $member) {
            if ($this->quota->countAbsence($session, $member->id)) {
                $counted[] = (int) $member->student_id;
            }
        }

        return $counted;
    }

    private function closeForgotten(): void
    {
        ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)
            ->where('scheduled_at', '<', now()->subHours(self::HOURS_AFTER_WINDOW))
            ->get()
            ->filter(fn (ClassroomSession $s) => ($closes = $s->getBroadcastWindow()['closes_at']) && $closes->lt(now()->subHours(self::HOURS_AFTER_WINDOW)))
            ->reject(fn (ClassroomSession $s) => $s->teacher_connected_at !== null && $s->teacher_disconnected_at === null
                && $s->scheduled_at->gt(now()->subDay()))
            ->each(function (ClassroomSession $s) {
                $s->normalizePrematureActiveState();
                $s->invalidateRelatedCaches();
            });
    }
}
