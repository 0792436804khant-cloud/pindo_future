<?php

namespace App\Policies;

use App\Models\ClassroomSession;
use App\Models\User;

class ClassroomSessionPolicy
{
    /**
     * Open and close students' microphones, and turn speaking mode on or off: only the session's
     * teacher. (Institution owners and managers will be added with the Languages & Academies branch.)
     */
    public function manageSpeaking(User $user, ClassroomSession $session): bool
    {
        return $user->id === $session->user_id;
    }
}
