<?php

namespace App\Policies;

use App\Models\StudyCohort;
use App\Models\User;

class StudyCohortPolicy
{
    /** Speaking mode: the cohort's teacher sees how much each student speaks across its sessions. */
    public function viewSpeakingReport(User $user, StudyCohort $cohort): bool
    {
        return $user->id === $cohort->teacher_id;
    }
}
