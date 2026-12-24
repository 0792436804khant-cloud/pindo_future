<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Our own LiveKit servers, and which one each live class runs on.
 *
 * A class reserves a place for every enrolled student while it runs: `media_seats` > 0 means the
 * places are held. `media_server_id` is empty for a class on the default server of the environment
 * (LIVEKIT_URL), and is kept after the class so that its late webhooks still find their server.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('media_servers', function (Blueprint $table) {
            $table->id();
            $table->string('name', 80);
            $table->string('url', 190)->unique();       // wss://...
            $table->string('api_key', 120)->unique();   // public half: names the server in webhooks
            $table->text('api_secret');                 // encrypted by the model
            $table->unsignedInteger('capacity');        // students at the same time
            $table->boolean('is_enabled')->default(true);
            $table->boolean('supports_recording')->default(false);
            $table->unsignedInteger('failures')->default(0);
            $table->timestamp('failing_since')->nullable();
            $table->timestamp('checked_at')->nullable();
            $table->string('last_error', 250)->nullable();
            $table->unsignedInteger('rooms_count')->default(0);
            $table->unsignedInteger('participants_count')->default(0);
            $table->timestamps();
        });

        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->foreignId('media_server_id')->nullable()->constrained('media_servers')->nullOnDelete();
            $table->unsignedInteger('media_seats')->default(0)->index();
            $table->timestamp('media_assigned_at')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->dropConstrainedForeignId('media_server_id');
            $table->dropIndex(['media_seats']);
            $table->dropColumn(['media_seats', 'media_assigned_at']);
        });
        Schema::dropIfExists('media_servers');
    }
};
