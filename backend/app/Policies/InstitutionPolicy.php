<?php

namespace App\Policies;

use App\Models\Institution;
use App\Models\User;
use App\Support\InstitutionAccess;

class InstitutionPolicy
{
    /** An approved institution has a public page; otherwise only its people and reviewers see it. */
    public function view(?User $user, Institution $institution): bool
    {
        if ($institution->isApproved()) {
            return true;
        }
        if ($user === null) {
            return false;
        }

        return InstitutionAccess::isOwner($user, $institution)
            || InstitutionAccess::isActiveMember($user, $institution)
            || $user->hasPermission('institutions.view');
    }

    /** Name, description, logo... A suspended institution cannot change its profile. */
    public function update(User $user, Institution $institution): bool
    {
        return InstitutionAccess::isOwner($user, $institution)
            && $institution->status !== Institution::STATUS_SUSPENDED;
    }

    /** Invite and remove teachers, name managers. Only the owner names managers (see manageManagers). */
    public function manageMembers(User $user, Institution $institution): bool
    {
        return InstitutionAccess::canManage($user, $institution);
    }

    public function manageManagers(User $user, Institution $institution): bool
    {
        return $institution->isApproved() && InstitutionAccess::isOwner($user, $institution);
    }

    /** Create the institution's cohorts and courses and assign their teachers. */
    public function manageCohorts(User $user, Institution $institution): bool
    {
        return InstitutionAccess::canManage($user, $institution);
    }

    /** Earnings and withdrawals belong to the owner alone (decision: the institution takes its cohorts' money). */
    public function manageMoney(User $user, Institution $institution): bool
    {
        return $institution->isApproved() && InstitutionAccess::isOwner($user, $institution);
    }

    /** Approve or reject from the owner's ID card. */
    public function review(User $user, Institution $institution): bool
    {
        return $user->hasPermission('institutions.approve');
    }

    public function suspend(User $user, Institution $institution): bool
    {
        return $user->hasPermission('institutions.suspend');
    }

    /** The owner's ID card: the owner and the reviewers only. */
    public function viewIdDocument(User $user, Institution $institution): bool
    {
        return InstitutionAccess::isOwner($user, $institution) || $user->hasPermission('institutions.approve');
    }
}
