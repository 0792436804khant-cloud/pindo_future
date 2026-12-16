<?php

namespace App\Http\Controllers\Concerns;

use App\Models\ClassroomSession;
use App\Support\SessionParticipants;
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

        if (SessionParticipants::allows($session, $user)) {
            return;
        }

        abort(403, $session->cohort_id
            ? 'غير مصرح لك بدخول محادثة أو حضور هذه الحصة لعدم وجود اشتراك فعال في الفوج.'
            : 'Enrollment required for this session.');
    }
}
