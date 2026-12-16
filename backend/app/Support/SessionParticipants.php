<?php

namespace App\Support;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\Enrollment;
use App\Models\Role;
use App\Models\User;

/**
 * Who belongs to a live session: its instructor, admins, active cohort members (or students who
 * spent a credit on this session) and students enrolled in the session's course.
 */
class SessionParticipants
{
    public static function isInstructorOrAdmin(ClassroomSession $session, User $user): bool
    {
        return $user->id === $session->user_id || $user->hasRole(Role::ADMIN);
    }

    public static function allows(ClassroomSession $session, User $user): bool
    {
        if (self::isInstructorOrAdmin($session, $user)) {
            return true;
        }

        if ($session->cohort_id) {
            return CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $user->id)
                ->where('status', 'active')
                ->exists()
                || CreditLedger::where('student_id', $user->id)
                    ->where('classroom_session_id', $session->id)
                    ->exists();
        }

        $session->loadMissing('lesson.module.course');
        $course = $session->lesson?->module?->course;
        if ($course) {
            return Enrollment::where('user_id', $user->id)
                ->where('course_id', $course->id)
                ->where('status', Enrollment::STATUS_ACTIVE)
                ->exists();
        }

        return true;
    }
}
