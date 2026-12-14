<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Network and encoder measurements taken by the app during a live class (about one row every
 * 5 seconds per participant), read by `live:quality-report`. Rows are deleted after 30 days.
 * No IP address is ever stored.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('live_quality_samples', function (Blueprint $table) {
            $table->id();
            $table->foreignId('classroom_session_id')->constrained('classroom_sessions')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('role', 20);
            $table->string('platform', 20);
            $table->string('network_type', 20)->nullable();
            $table->json('metrics');
            $table->timestamp('sampled_at');
            $table->timestamp('created_at')->useCurrent()->index();

            $table->index(['classroom_session_id', 'sampled_at'], 'live_quality_session_time_idx');
            $table->index('user_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('live_quality_samples');
    }
};
