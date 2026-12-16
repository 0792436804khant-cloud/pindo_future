<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Speaking mode: how long each student was heard in a session, measured by the teacher's app
 * from LiveKit's active-speaker detection and reported in batches.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('session_speaking_stats', function (Blueprint $table) {
            $table->id();
            $table->foreignId('classroom_session_id')->constrained('classroom_sessions')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->unsignedInteger('spoken_seconds')->default(0);
            $table->timestamp('last_reported_at')->nullable();
            $table->timestamps();

            $table->unique(['classroom_session_id', 'student_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('session_speaking_stats');
    }
};
