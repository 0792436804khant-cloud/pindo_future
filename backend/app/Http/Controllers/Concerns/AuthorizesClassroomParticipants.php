<?php

namespace App\Http\Controllers\Concerns;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\Enrollment;
use App\Models\Role;
use Illuminate\Support\Facades\Auth;

trait AuthorizesClassroomParticipants
{
    /**
     * Protect minor students inside cohort/course sessions: only the instructor, admins, active
     * cohort members (or students who spent a credit on this session) and enrolled course students
     * may read or post session content (chat, whiteboard, attendance).
     */
    protected function authorizeSessionParticipant(ClassroomSession $session): void
    {
        $user = Auth::user();
        if (! $user) {
            abort(401, 'Authentication required.');
        }

        if ($user->id === $session->user_id || $user->hasRole(Role::ADMIN)) {
            return;
        }

        if ($session->cohort_id) {
            $isMember = CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $user->id)
                ->where('status', 'active')
                ->exists();
            $hasCreditUsage = CreditLedger::where('student_id', $user->id)
                ->where('classroom_session_id', $session->id)
                ->exists();

            abort_unless(
                $isMember || $hasCreditUsage,
                403,
                'غير مصرح لك بدخول محادثة أو حضور هذه الحصة لعدم وجود اشتراك فعال في الفوج.'
            );
            return;
        }

        $session->loadMissing('lesson.module.course');
        $course = $session->lesson?->module?->course;
        if ($course) {
            $isEnrolled = Enrollment::where('user_id', $user->id)
                ->where('course_id', $course->id)
                ->where('status', Enrollment::STATUS_ACTIVE)
                ->exists();
            abort_unless($isEnrolled, 403, 'Enrollment required for this session.');
        }
    }
}
