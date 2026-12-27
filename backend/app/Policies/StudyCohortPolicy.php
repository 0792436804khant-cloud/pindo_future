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

    /** Accept or refuse students who ask to enter a free cohort. */
    public function answerJoinRequests(User $user, StudyCohort $cohort): bool
    {
        return InstitutionAccess::canManageCohort($user, $cohort);
    }

    /** Agree with the administration about free offers: whoever sets the cohort's prices. */
    public function manageFree(User $user, StudyCohort $cohort): bool
    {
        return $cohort->belongsToInstitution()
            ? $cohort->institution !== null && InstitutionAccess::canManage($user, $cohort->institution)
            : $user->id === $cohort->teacher_id;
    }
}
