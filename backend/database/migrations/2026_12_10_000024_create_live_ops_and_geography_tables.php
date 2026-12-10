<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Admin control center, phases 3 and 4.
 *
 * - live_events: every LiveKit webhook (room_started, participant_joined, egress_ended...), so
 *   the Live Ops center reads what happened instead of polling every table.
 * - live_alerts: problems detected from those events (class not started, teacher dropped,
 *   low attendance, recording failed, shared account), deduplicated per session and kind.
 * - classroom_sessions: live counters kept up to date by the webhooks.
 * - communes: the 1,541 Algerian communes (69 wilayas, Law 26-06 of 2026) with their centre point,
 *   so teachers can be placed on the map by commune (never by home address or GPS).
 * - teacher_visits: field visits to a teacher (contract, filming) recorded on the teacher card.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('live_events', function (Blueprint $table) {
            $table->id();
            $table->string('event_id', 80)->nullable()->unique(); // LiveKit's id: webhooks may be retried
            $table->foreignId('classroom_session_id')->nullable()->constrained('classroom_sessions')->nullOnDelete();
            $table->string('room', 120)->index();
            $table->string('event', 40)->index();
            $table->string('participant_identity', 120)->nullable();
            $table->string('participant_sid', 80)->nullable();
            $table->json('payload')->nullable();
            $table->timestamp('occurred_at')->index();
            $table->timestamp('created_at')->useCurrent();
        });

        Schema::create('live_alerts', function (Blueprint $table) {
            $table->id();
            $table->foreignId('classroom_session_id')->nullable()->constrained('classroom_sessions')->cascadeOnDelete();
            $table->string('type', 40)->index();       // not_started | teacher_dropped | low_attendance | recording_failed | shared_account
            $table->string('severity', 10)->default('warning'); // info | warning | critical
            $table->string('dedupe_key', 160)->unique();
            $table->text('message');
            $table->json('data')->nullable();
            $table->timestamp('resolved_at')->nullable()->index();
            $table->foreignId('resolved_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->unsignedInteger('live_participants_count')->default(0);
            $table->unsignedInteger('peak_participants_count')->default(0);
            $table->timestamp('room_started_at')->nullable();
            $table->timestamp('teacher_connected_at')->nullable();
            $table->timestamp('teacher_disconnected_at')->nullable();
            $table->string('recording_status', 20)->nullable(); // recording | saved | failed
        });

        Schema::create('communes', function (Blueprint $table) {
            $table->id();                                   // geoalgeria commune id (stable)
            $table->unsignedTinyInteger('wilaya_code')->index();
            $table->string('name_ar', 120);
            $table->string('name_fr', 120);
            $table->string('daira_fr', 120)->nullable();
            $table->string('postal_code', 10)->nullable();
            $table->decimal('latitude', 9, 6)->nullable();
            $table->decimal('longitude', 9, 6)->nullable();
        });

        Schema::table('users', function (Blueprint $table) {
            $table->foreignId('commune_id')->nullable()->constrained('communes')->nullOnDelete();
        });

        Schema::create('teacher_visits', function (Blueprint $table) {
            $table->id();
            $table->foreignId('teacher_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('staff_id')->nullable()->constrained('users')->nullOnDelete();
            $table->date('visited_on');
            $table->string('purpose', 20);                 // contract | filming | other
            $table->text('outcome')->nullable();
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('teacher_visits');
        Schema::table('users', fn (Blueprint $t) => $t->dropConstrainedForeignId('commune_id'));
        Schema::dropIfExists('communes');
        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->dropColumn([
                'live_participants_count', 'peak_participants_count', 'room_started_at',
                'teacher_connected_at', 'teacher_disconnected_at', 'recording_status',
            ]);
        });
        Schema::dropIfExists('live_alerts');
        Schema::dropIfExists('live_events');
    }
};
