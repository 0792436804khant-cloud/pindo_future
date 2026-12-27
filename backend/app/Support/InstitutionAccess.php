<?php

namespace App\Support;

use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;

/**
 * Who may do what in a language school or academy. Used by the policies and the services so the
 * rules live in one place.
 *
 * - owner: the institution account. Manages everything, receives the money (once approved).
 * - manager: a teacher the owner made manager. Manages teachers and cohorts, never the money.
 * - teacher: teaches the cohorts assigned to them.
 */
final class InstitutionAccess
{
    public static function isOwner(User $user, Institution $institution): bool
    {
        return $user->id === $institution->owner_id && $user->hasRole(Role::INSTITUTION);
    }

    /** The member's role while active (manager | teacher), or null. */
    public static function memberRole(User $user, Institution $institution): ?string
    {
        return InstitutionMember::where('institution_id', $institution->id)
            ->where('user_id', $user->id)
            ->where('status', InstitutionMember::STATUS_ACTIVE)
            ->value('role');
    }

    public static function isActiveMember(User $user, Institution $institution): bool
    {
        return self::memberRole($user, $institution) !== null;
    }

    /** Owner or manager of an approved institution: may manage its teachers and cohorts. */
    public static function canManage(User $user, Institution $institution): bool
    {
        if (! $institution->isApproved()) {
            return false;
        }

        return self::isOwner($user, $institution)
            || self::memberRole($user, $institution) === InstitutionMember::ROLE_MANAGER;
    }

    /** Approved institutions this person runs, as owner or manager. @return list<int> */
    public static function managedInstitutionIds(User $user): array
    {
        $managed = InstitutionMember::where('user_id', $user->id)
            ->where('status', InstitutionMember::STATUS_ACTIVE)
            ->where('role', InstitutionMember::ROLE_MANAGER)
            ->select('institution_id');

        return Institution::approved()
            ->where(fn ($q) => $q->whereIn('id', $managed)
                ->when($user->hasRole(Role::INSTITUTION), fn ($q) => $q->orWhere('owner_id', $user->id)))
            ->pluck('id')->all();
    }

    /** May run this cohort's classes and see its reports: its teacher, or its institution's managers. */
    public static function canManageCohort(User $user, StudyCohort $cohort): bool
    {
        if ($user->id === $cohort->teacher_id) {
            return true;
        }
        $institution = $cohort->institution;

        return $institution !== null && self::canManage($user, $institution);
    }
}
