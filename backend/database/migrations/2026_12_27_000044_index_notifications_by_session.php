<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

/** Ending or moving a class removes its notices: without this, by reading every notification of the platform. */
return new class extends Migration
{
    public function up(): void
    {
        if (DB::getDriverName() === 'pgsql') {
            DB::statement("create index if not exists app_notifications_session_index on app_notifications ((data->>'session_id'))");
        }
    }

    public function down(): void
    {
        if (DB::getDriverName() === 'pgsql') {
            DB::statement('drop index if exists app_notifications_session_index');
        }
    }
};
