<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Price and split of the package as they were when the student sent the receipt.
        Schema::table('orders', function (Blueprint $table) {
            $table->json('pricing_snapshot')->nullable()->after('amount');
        });

        // The library can end before the membership (a full bundle renewed with live sessions only).
        Schema::table('cohort_members', function (Blueprint $table) {
            $table->timestamp('library_ends_at')->nullable()->after('library_access_since');
        });

        // One row per student and session counted in the subscription's quota.
        Schema::create('session_quota_uses', function (Blueprint $table) {
            $table->id();
            $table->foreignId('cohort_id')->constrained('study_cohorts')->cascadeOnDelete();
            $table->foreignId('classroom_session_id')->constrained('classroom_sessions')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->timestamps();

            $table->unique(['classroom_session_id', 'student_id']);
        });

        // Sessions already attended were counted by the old code: do not count them again when a
        // student comes back to a class that is running during the update.
        DB::table('session_quota_uses')->insertUsing(
            ['cohort_id', 'classroom_session_id', 'student_id', 'created_at', 'updated_at'],
            DB::table('classroom_attendances')
                ->join('classroom_sessions', 'classroom_sessions.session_id', '=', 'classroom_attendances.session_id')
                ->join('users', 'users.id', '=', 'classroom_attendances.user_id')
                ->whereNotNull('classroom_sessions.cohort_id')
                ->where('classroom_sessions.session_category', 'regular')
                ->where('users.role', 'student')
                ->groupBy('classroom_sessions.cohort_id', 'classroom_sessions.id', 'users.id')
                ->selectRaw('classroom_sessions.cohort_id, classroom_sessions.id, users.id, min(classroom_attendances.created_at), min(classroom_attendances.created_at)')
        );
    }

    public function down(): void
    {
        Schema::dropIfExists('session_quota_uses');
        Schema::table('cohort_members', fn (Blueprint $table) => $table->dropColumn('library_ends_at'));
        Schema::table('orders', fn (Blueprint $table) => $table->dropColumn('pricing_snapshot'));
    }
};
