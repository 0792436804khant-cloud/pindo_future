<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * One row a day for each media server, and one for all the classes together (`scope` = "all",
 * without a server): how full it got, so that the next server is bought on real numbers.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::create('media_server_daily_stats', function (Blueprint $table) {
            $table->id();
            $table->date('day');                 // Algerian day
            $table->string('scope', 30);         // all | server:<id>
            $table->foreignId('media_server_id')->nullable()->constrained('media_servers')->cascadeOnDelete();
            $table->unsignedInteger('capacity')->default(0);
            $table->unsignedInteger('peak_seats')->default(0);
            $table->unsignedInteger('peak_participants')->default(0);
            $table->unsignedInteger('classes_count')->default(0);
            $table->unsignedInteger('down_minutes')->default(0);
            $table->timestamps();

            $table->unique(['day', 'scope']);
            $table->index(['media_server_id', 'day']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('media_server_daily_stats');
    }
};
