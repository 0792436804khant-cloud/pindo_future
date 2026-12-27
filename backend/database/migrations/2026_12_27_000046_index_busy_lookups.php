<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** PostgreSQL does not index foreign keys by itself: these are read on busy pages or when money moves. */
return new class extends Migration
{
    private const INDEXES = [
        'study_cohorts' => [['teacher_id'], ['institution_id']],
        'orders' => [['cohort_id'], ['course_id']],
        'teacher_earnings' => [['order_id'], ['payout_id'], ['cohort_id'], ['institution_id'], ['created_at']],
        'courses' => [['teacher_id']],
        'course_modules' => [['course_id']],
        'course_lessons' => [['course_module_id'], ['classroom_session_id']],
        'enrollments' => [['course_id']],
        'parent_student' => [['student_id']],
        'credit_ledgers' => [['classroom_session_id']],
        'classroom_whiteboard_snapshots' => [['session_id', 'version']],
    ];

    public function up(): void
    {
        $this->each(function (Blueprint $table, array $columns, bool $exists) {
            if (! $exists) {
                $table->index($columns);
            }
        });
    }

    public function down(): void
    {
        $this->each(function (Blueprint $table, array $columns, bool $exists) {
            if ($exists) {
                $table->dropIndex($columns);
            }
        });
    }

    private function each(Closure $change): void
    {
        foreach (self::INDEXES as $name => $indexes) {
            $names = array_column(Schema::getIndexes($name), 'name');
            Schema::table($name, function (Blueprint $table) use ($change, $name, $indexes, $names) {
                foreach ($indexes as $columns) {
                    $change($table, $columns, in_array("{$name}_" . implode('_', $columns) . '_index', $names, true));
                }
            });
        }
    }
};
