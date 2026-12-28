<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/** Students follow a teacher's page and hear about each new cohort once. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('teacher_followers', function (Blueprint $table) {
            $table->id();
            $table->foreignId('teacher_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->timestamps();

            $table->unique(['teacher_id', 'student_id']);
            $table->index('student_id');
        });

        Schema::table('study_cohorts', function (Blueprint $table) {
            // When the teacher's followers were told that this cohort is open.
            $table->timestamp('followers_told_at')->nullable();
        });

        // Cohorts already open are not news. Those waiting for the administration still are.
        DB::table('study_cohorts')->where('is_active', true)
            ->where(fn ($q) => $q->whereNull('free_status')->orWhere('free_status', 'approved'))
            ->update(['followers_told_at' => now()]);
    }

    public function down(): void
    {
        Schema::table('study_cohorts', fn (Blueprint $table) => $table->dropColumn('followers_told_at'));
        Schema::dropIfExists('teacher_followers');
    }
};
