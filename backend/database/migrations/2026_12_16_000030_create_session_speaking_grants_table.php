<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Speaking mode: which students the teacher let speak in a live session, and when. A grant is
 * active while revoked_at is empty; it outlives reconnects and is closed when the session ends.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('session_speaking_grants', function (Blueprint $table) {
            $table->id();
            $table->foreignId('classroom_session_id')->constrained('classroom_sessions')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('granted_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('granted_at');
            $table->timestamp('revoked_at')->nullable();
            $table->foreignId('revoked_by')->nullable()->constrained('users')->nullOnDelete();
            $table->string('reason', 40)->nullable();
            $table->timestamps();

            $table->index(['classroom_session_id', 'revoked_at']);
            $table->index(['classroom_session_id', 'student_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('session_speaking_grants');
    }
};
