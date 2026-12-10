<?php

namespace App\Services\Admin;

use App\Models\User;
use App\Support\Admin\AcademicLevels;
use Illuminate\Database\Eloquent\Builder;

/**
 * Restricts what a staff member sees to their wilayas / academic levels. A supervisor for
 * Constantine only ever gets Constantine's teachers, students, classes and cohorts.
 */
class StaffScopeService
{
    /** Teachers or students (users table). */
    public function users(Builder $query, ?User $staff, string $kind = 'teacher'): Builder
    {
        if (! $staff) {
            return $query;
        }
        $wilayas = $staff->scopedWilayas();
        $levels = $staff->scopedLevels();
        $table = $query->getModel()->getTable();

        if ($wilayas !== null) {
            $query->whereIn("{$table}.wilaya", $wilayas);
        }
        if ($levels !== null) {
            $column = $kind === 'teacher' ? "CAST({$table}.teaching_levels AS TEXT)" : "{$table}.academic_level";
            $this->whereLevelText($query, $column, $levels);
        }

        return $query;
    }

    /** Classroom sessions, through their teacher. */
    public function sessions(Builder $query, ?User $staff): Builder
    {
        if (! $staff || ($staff->scopedWilayas() === null && $staff->scopedLevels() === null)) {
            return $query;
        }

        return $query->whereHas('teacher', fn (Builder $teacher) => $this->users($teacher, $staff, 'teacher'));
    }

    /** Study cohorts: by teacher wilaya and the cohort's own academic level. */
    public function cohorts(Builder $query, ?User $staff): Builder
    {
        if (! $staff) {
            return $query;
        }
        $wilayas = $staff->scopedWilayas();
        $levels = $staff->scopedLevels();
        if ($wilayas !== null) {
            $query->whereHas('teacher', fn (Builder $t) => $t->whereIn('wilaya', $wilayas));
        }
        if ($levels !== null) {
            $this->whereLevelText($query, $query->getModel()->getTable() . '.academic_level', $levels);
        }

        return $query;
    }

    /** True when $staff may act on $user (a teacher or a student). */
    public function allowsUser(?User $staff, User $user): bool
    {
        if (! $staff || $staff->isSuperAdmin()) {
            return true;
        }
        $wilayas = $staff->scopedWilayas();
        if ($wilayas !== null && ! in_array((int) $user->wilaya, $wilayas, true)) {
            return false;
        }
        $levels = $staff->scopedLevels();
        if ($levels !== null) {
            $value = $user->role === 'teacher' ? (array) ($user->teaching_levels ?? []) : (string) $user->academic_level;

            return AcademicLevels::matches($levels, $value);
        }

        return true;
    }

    /** Free-text level column contains one of the fragments of the scoped level codes. */
    private function whereLevelText(Builder $query, string $columnSql, array $levels): void
    {
        $fragments = AcademicLevels::fragments($levels);
        $query->where(function (Builder $q) use ($columnSql, $fragments) {
            foreach ($fragments as $fragment) {
                $q->orWhereRaw("LOWER({$columnSql}) LIKE ?", ['%' . $fragment . '%']);
            }
        });
    }
}
