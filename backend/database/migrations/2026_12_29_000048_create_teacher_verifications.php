<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** What a teacher sends to have their account verified. The decision itself stays on the user. */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('teacher_verifications', function (Blueprint $table) {
            $table->id();
            $table->foreignId('teacher_id')->unique()->constrained('users')->cascadeOnDelete();
            // Who they are: App\Models\TeacherVerification::KINDS. Being a state teacher is never required.
            $table->string('kind', 40)->nullable();
            $table->string('kind_details', 200)->nullable();
            $table->string('id_document_type', 40)->nullable();
            $table->string('id_document_path')->nullable();
            // Optional: a diploma, a work certificate, a student card...
            $table->string('proof_type', 40)->nullable();
            $table->string('proof_path')->nullable();
            $table->timestamp('submitted_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('teacher_verifications');
    }
};
