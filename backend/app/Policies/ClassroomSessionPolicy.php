<?php

namespace App\Policies;

use App\Models\ClassroomSession;
use App\Models\User;

class ClassroomSessionPolicy
{
    /**
     * Open and close students' microphones, and turn speaking mode on or off: only the session's
     * teacher, who is in the room. In an institution's cohort that is the teacher the institution
     * assigned; the owner and managers follow participation through the cohort speaking report
     * (StudyCohortPolicy::viewSpeakingReport) and never control a class they are not in.
     */
    public function manageSpeaking(User $user, ClassroomSession $session): bool
    {
        return $user->id === $session->user_id;
    }
}
