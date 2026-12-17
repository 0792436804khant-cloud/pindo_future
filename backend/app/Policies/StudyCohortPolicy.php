<?php

namespace App\Policies;

use App\Models\StudyCohort;
use App\Models\User;
use App\Support\InstitutionAccess;

class StudyCohortPolicy
{
    /**
     * Speaking mode: how much each student speaks across the cohort's sessions. The cohort's
     * teacher, and for an institution's cohort its owner and managers.
     */
    public function viewSpeakingReport(User $user, StudyCohort $cohort): bool
    {
        return InstitutionAccess::canManageCohort($user, $cohort);
    }
}
