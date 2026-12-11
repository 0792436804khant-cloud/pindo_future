<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * A library subscriber sees only the recordings made from the day their library access began,
 * never the cohort's earlier recordings.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('cohort_members', function (Blueprint $table) {
            $table->timestamp('library_access_since')->nullable()->after('library_access');
        });

        // Existing subscribers: access began when they joined the cohort.
        DB::table('cohort_members')
            ->whereNull('library_access_since')
            ->where(fn ($q) => $q->where('library_access', true)->orWhereNull('library_access'))
            ->update(['library_access_since' => DB::raw('COALESCE(joined_at, created_at)')]);
    }

    public function down(): void
    {
        Schema::table('cohort_members', function (Blueprint $table) {
            $table->dropColumn('library_access_since');
        });
    }
};
