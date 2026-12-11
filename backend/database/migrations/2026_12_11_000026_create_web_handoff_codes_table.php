<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * One-time codes that sign a mobile user into the web app (used by the Google Play build to
 * finish a subscription on the website). Only the SHA-256 of the code is stored.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('web_handoff_codes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('code_hash', 64)->unique();
            $table->json('intent')->nullable();
            $table->timestamp('expires_at')->index();
            $table->timestamp('used_at')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('web_handoff_codes');
    }
};
