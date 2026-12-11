<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** When the teacher was warned that an old recording will be deleted (retention policy). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('session_recordings', function (Blueprint $table) {
            $table->timestamp('retention_warned_at')->nullable()->index();
        });
    }

    public function down(): void
    {
        Schema::table('session_recordings', function (Blueprint $table) {
            $table->dropIndex(['retention_warned_at']);
            $table->dropColumn('retention_warned_at');
        });
    }
};
