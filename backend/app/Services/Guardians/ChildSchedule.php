<?php

namespace App\Services\Guardians;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;

/** The coming classes of one child: those of their own cohorts and courses, and nobody else's. */
class ChildSchedule
{
    /** @return Collection<int, ClassroomSession> */
    public function upcoming(User $student, int $limit = 15): Collection
    {
        $cohorts = CohortMember::active()->where('student_id', $student->id)->pluck('cohort_id');
        $courses = Enrollment::active()->where('user_id', $student->id)->pluck('course_id');
        if ($cohorts->isEmpty() && $courses->isEmpty()) {
            return collect();
        }

        $sessions = ClassroomSession::whereIn('status', [ClassroomSession::STATUS_ACTIVE, ClassroomSession::STATUS_SCHEDULED])
            ->where(fn (Builder $q) => $q->whereIn('cohort_id', $cohorts)
                ->orWhereHas('lesson.module', fn (Builder $m) => $m->whereIn('course_id', $courses)))
            // Older ones have missed their hour: no need to load them to drop them.
            ->where(fn (Builder $q) => $q->whereNull('scheduled_at')->orWhere('scheduled_at', '>=', now()->subDays(2)))
            ->with(['teacher:id,name', 'cohort:id,name', 'lesson.module.course:id,title'])
            ->get();

        return ClassroomSession::sortUpcomingCollection($sessions)->take($limit)->values();
    }
}
