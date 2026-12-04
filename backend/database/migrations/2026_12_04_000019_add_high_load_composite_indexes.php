<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->index(['cohort_id', 'status', 'scheduled_at'], 'idx_cs_cohort_status_sched');
            $table->index(['user_id', 'status', 'scheduled_at'], 'idx_cs_user_status_sched');
        });

        Schema::table('cohort_members', function (Blueprint $table) {
            $table->index(['student_id', 'status', 'cohort_id'], 'idx_cm_student_status_cohort');
            $table->index(['cohort_id', 'status', 'library_access'], 'idx_cm_cohort_status_lib');
        });

        Schema::table('cohort_message_reads', function (Blueprint $table) {
            $table->index(['user_id', 'read_at', 'message_id'], 'idx_cmr_user_read_msg');
        });

        Schema::table('parent_student', function (Blueprint $table) {
            $table->index(['parent_id', 'status', 'student_id'], 'idx_ps_parent_status_student');
        });

        Schema::table('classroom_attendances', function (Blueprint $table) {
            $table->index(['user_id', 'session_id'], 'idx_ca_user_session');
        });

        Schema::table('session_recordings', function (Blueprint $table) {
            $table->index(['classroom_session_id', 'is_published'], 'idx_sr_session_pub');
        });
    }

    public function down(): void
    {
        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->dropIndex('idx_cs_cohort_status_sched');
            $table->dropIndex('idx_cs_user_status_sched');
        });

        Schema::table('cohort_members', function (Blueprint $table) {
            $table->dropIndex('idx_cm_student_status_cohort');
            $table->dropIndex('idx_cm_cohort_status_lib');
        });

        Schema::table('cohort_message_reads', function (Blueprint $table) {
            $table->dropIndex('idx_cmr_user_read_msg');
        });

        Schema::table('parent_student', function (Blueprint $table) {
            $table->dropIndex('idx_ps_parent_status_student');
        });

        Schema::table('classroom_attendances', function (Blueprint $table) {
            $table->dropIndex('idx_ca_user_session');
        });

        Schema::table('session_recordings', function (Blueprint $table) {
            $table->dropIndex('idx_sr_session_pub');
        });
    }
};
