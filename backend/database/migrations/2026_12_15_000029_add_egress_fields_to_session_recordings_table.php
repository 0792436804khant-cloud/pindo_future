<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('session_recordings', function (Blueprint $table) {
            // Set when LiveKit records the class on its servers (egress); null for device uploads.
            $table->string('egress_id', 64)->nullable()->unique()->after('processing_status');
            $table->string('egress_status', 30)->nullable()->after('egress_id');
            $table->string('egress_error', 500)->nullable()->after('egress_status');
        });
    }

    public function down(): void
    {
        Schema::table('session_recordings', function (Blueprint $table) {
            $table->dropUnique(['egress_id']);
            $table->dropColumn(['egress_id', 'egress_status', 'egress_error']);
        });
    }
};
