<?php

namespace App\Support;

use App\Models\StudyCohort;

/** Which of the teacher's cohorts this is (first, second...), in the order they were created. */
class CohortNumber
{
    public static function label(StudyCohort $cohort): string
    {
        $teacherId = $cohort->teacher_id;
        $ids = once(fn () => StudyCohort::where('teacher_id', $teacherId)->orderBy('id')->pluck('id')->all());
        $number = array_search($cohort->id, $ids, true);

        return $number === false ? 'الفوج' : 'الفوج ' . ($number + 1) . ' من ' . count($ids);
    }
}
