<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\SessionSpeakingGrant;
use App\Models\SessionSpeakingStat;
use App\Models\StudyCohort;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;

/**
 * Speaking mode reports: how long each student was allowed to speak (from the grants, exact)
 * and how long they were actually heard (measured by the teacher's app, kept within the
 * time they were allowed).
 */
class SpeakingReportService
{
    /** Measurements may still arrive this long after the class ended (the app's last batch). */
    public const LATE_REPORT_MINUTES = 10;

    /** Rounding and network delay: speaking time may exceed the allowed time by this much. */
    private const SLACK_SECONDS = 15;

    /**
     * Adds measured speaking time. Students never given the word in this session are ignored, and
     * a student's total never exceeds the time they were allowed to speak.
     *
     * @param  array<int, array{student_id:int, seconds:int}>  $items
     * @return int how many students were updated
     */
    public function recordActivity(ClassroomSession $session, array $items): int
    {
        if ($session->isEnded() && $session->ended_at?->lt(now()->subMinutes(self::LATE_REPORT_MINUTES))) {
            return 0;
        }

        $perStudent = [];
        foreach ($items as $item) {
            $id = (int) $item['student_id'];
            $perStudent[$id] = ($perStudent[$id] ?? 0) + max(0, (int) $item['seconds']);
        }

        $grants = $session->speakingGrants()->whereIn('student_id', array_keys($perStudent))->get()->groupBy('student_id');
        $updated = 0;

        foreach ($perStudent as $studentId => $seconds) {
            $studentGrants = $grants->get($studentId);
            if ($seconds === 0 || $studentGrants === null) {
                continue;
            }
            $allowed = $this->allowedSeconds($studentGrants, $session) + self::SLACK_SECONDS;

            DB::transaction(function () use ($session, $studentId, $seconds, $allowed) {
                $stat = SessionSpeakingStat::where('classroom_session_id', $session->id)
                    ->where('student_id', $studentId)
                    ->lockForUpdate()
                    ->first()
                    ?? SessionSpeakingStat::create([
                        'classroom_session_id' => $session->id,
                        'student_id' => $studentId,
                        'spoken_seconds' => 0,
                    ]);
                $stat->forceFill([
                    'spoken_seconds' => min($allowed, $stat->spoken_seconds + $seconds),
                    'last_reported_at' => now(),
                ])->save();
            });
            $updated++;
        }

        return $updated;
    }

    /** One line per student who was given the word in this session. */
    public function sessionReport(ClassroomSession $session): array
    {
        $grants = $session->speakingGrants()->with('student:id,name')->get()->groupBy('student_id');
        $spoken = SessionSpeakingStat::where('classroom_session_id', $session->id)->pluck('spoken_seconds', 'student_id');

        $students = $grants->map(fn (Collection $studentGrants, int $studentId) => [
            'student_id' => $studentId,
            'name' => $studentGrants->first()->student?->name ?? 'تلميذ',
            'grants_count' => $studentGrants->count(),
            'allowed_seconds' => $this->allowedSeconds($studentGrants, $session),
            'spoken_seconds' => (int) ($spoken[$studentId] ?? 0),
        ])->sortByDesc('spoken_seconds')->values();

        return [
            'session_id' => $session->session_id,
            'title' => $session->title,
            'students' => $students->all(),
            'totals' => [
                'students_who_spoke' => $students->where('spoken_seconds', '>', 0)->count(),
                'allowed_seconds' => $students->sum('allowed_seconds'),
                'spoken_seconds' => $students->sum('spoken_seconds'),
            ],
        ];
    }

    /**
     * Every active member of the cohort, those who never spoke included, with their totals over the
     * cohort's sessions.
     */
    public function cohortReport(StudyCohort $cohort): array
    {
        $sessions = $cohort->sessions()->get(['id', 'status', 'ended_at', 'started_at'])->keyBy('id');
        $sessionIds = $sessions->keys();

        $grants = SessionSpeakingGrant::whereIn('classroom_session_id', $sessionIds)->get();
        $spoken = SessionSpeakingStat::whereIn('classroom_session_id', $sessionIds)
            ->selectRaw('student_id, SUM(spoken_seconds) as total')
            ->groupBy('student_id')
            ->pluck('total', 'student_id');

        $members = $cohort->members()->where('status', 'active')->with('student:id,name')->get();
        $students = $members->map(function ($member) use ($grants, $sessions, $spoken) {
            $studentGrants = $grants->where('student_id', $member->student_id);
            $allowed = $studentGrants->groupBy('classroom_session_id')
                ->map(fn (Collection $g, int $sessionId) => $this->allowedSeconds($g, $sessions->get($sessionId)))
                ->sum();

            return [
                'student_id' => $member->student_id,
                'name' => $member->student?->name ?? 'تلميذ',
                'sessions_with_mic' => $studentGrants->pluck('classroom_session_id')->unique()->count(),
                'grants_count' => $studentGrants->count(),
                'allowed_seconds' => $allowed,
                'spoken_seconds' => (int) ($spoken[$member->student_id] ?? 0),
            ];
        })->sortByDesc('spoken_seconds')->values();

        return [
            'cohort_id' => $cohort->id,
            'name' => $cohort->name,
            'sessions_count' => $sessions->count(),
            'students' => $students->all(),
        ];
    }

    /** Time the microphone was open: from each grant to its revoke (or the class end, or now). */
    private function allowedSeconds(Collection $grants, ?ClassroomSession $session): int
    {
        $sessionEnd = $session?->ended_at;

        return (int) $grants->sum(function (SessionSpeakingGrant $grant) use ($sessionEnd) {
            if ($grant->granted_at === null) {
                return 0;
            }
            $end = $grant->revoked_at ?? $sessionEnd ?? Carbon::now();

            return max(0, (int) $grant->granted_at->diffInSeconds($end, false));
        });
    }
}
