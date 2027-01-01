<?php

namespace App\Services\Admin;

use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\ContentReport;
use App\Models\LiveAlert;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;

/** The teacher "performance card": activity, attendance, reliability, money. */
class TeacherPerformanceService
{
    /** @return array<string, int|float|string|null> */
    public function card(User $teacher, int $days = 30): array
    {
        $since = now()->subDays($days);
        $cohortIds = StudyCohort::where('teacher_id', $teacher->id)->pluck('id');
        $sessions = ClassroomSession::where('user_id', $teacher->id);

        $held = (clone $sessions)->where('status', ClassroomSession::STATUS_ENDED)->where('ended_at', '>=', $since)->get(['id', 'session_id', 'cohort_id', 'started_at', 'ended_at']);
        $planned = (clone $sessions)->where('scheduled_at', '>=', $since)->where('scheduled_at', '<=', now())->count();
        $cancelled = (clone $sessions)->where('status', ClassroomSession::STATUS_CANCELLED)->where('updated_at', '>=', $since)->count();

        // Classes the teacher never started, or left almost at once. Students lose nothing for them.
        $missed = (clone $sessions)->where('scheduled_at', '>=', $since)->where('scheduled_at', '<=', now())
            ->whereIn('status', [ClassroomSession::STATUS_SCHEDULED, ClassroomSession::STATUS_ENDED])
            ->get()->filter->wasMissedByTeacher()->count();

        // Attendance rate: distinct students present / active members of the cohort, per class.
        $rates = [];
        foreach ($held as $session) {
            if (! $session->cohort_id) {
                continue;
            }
            $expected = CohortMember::where('cohort_id', $session->cohort_id)->where('status', 'active')->count();
            if ($expected === 0) {
                continue;
            }
            $present = ClassroomAttendance::where('session_id', $session->session_id)->where('role', 'student')->distinct('user_id')->count('user_id');
            $rates[] = min(100, $present * 100 / $expected);
        }

        $minutes = $held->sum(fn ($s) => $s->started_at && $s->ended_at ? $s->started_at->diffInMinutes($s->ended_at) : 0);
        $sessionIds = (clone $sessions)->pluck('id');

        return [
            'cohorts' => $cohortIds->count(),
            'active_students' => CohortMember::whereIn('cohort_id', $cohortIds)->where('status', 'active')->distinct('student_id')->count('student_id'),
            'sessions_held' => $held->count(),
            'sessions_planned' => $planned,
            'sessions_cancelled' => $cancelled,
            'sessions_missed' => $missed,
            'hours_taught' => round($minutes / 60, 1),
            'attendance_rate' => $rates === [] ? null : round(array_sum($rates) / count($rates)),
            'late_or_missed_alerts' => LiveAlert::whereIn('classroom_session_id', $sessionIds)->whereIn('type', [LiveAlert::NOT_STARTED, LiveAlert::TEACHER_DROPPED])->where('created_at', '>=', $since)->count(),
            'reports' => ContentReport::where('reported_user_id', $teacher->id)->count(),
            'earned_net' => (float) TeacherEarning::where('teacher_id', $teacher->id)->sum('net_amount'),
            'earned_period' => (float) TeacherEarning::where('teacher_id', $teacher->id)->where('created_at', '>=', $since)->sum('net_amount'),
            'paid_out' => (float) TeacherPayout::where('teacher_id', $teacher->id)->where('status', TeacherPayout::STATUS_COMPLETED)->sum('amount'),
        ];
    }
}
