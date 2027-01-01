<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * A class that was taught uses one class of every subscription that covers it, also when the
     * student did not come. A class the teacher did not teach uses nothing.
     */
    public function up(): void
    {
        Schema::table('classroom_sessions', function (Blueprint $table) {
            // null: not settled yet. held | not_held | unknown | before_rule.
            $table->string('quota_outcome', 20)->nullable();
            $table->index(['quota_outcome', 'status']);
        });
        Schema::table('session_quota_uses', function (Blueprint $table) {
            $table->boolean('absent')->default(false);
        });
        Schema::table('cohort_members', function (Blueprint $table) {
            // Part of sessions_attended (the classes used up) that the student missed.
            $table->unsignedInteger('sessions_absent')->default(0);
            // Since when the subscription opens live classes without a break.
            $table->timestamp('live_since')->nullable();
        });

        // Classes from before this rule keep the balance the students already saw.
        DB::table('classroom_sessions')->whereIn('status', ['ended', 'cancelled'])
            ->orWhere(fn ($q) => $q->where('status', 'active')->where('scheduled_at', '<', now()->subDay()))
            ->update(['quota_outcome' => 'before_rule']);
    }

    public function down(): void
    {
        Schema::table('cohort_members', fn (Blueprint $table) => $table->dropColumn(['sessions_absent', 'live_since']));
        Schema::table('session_quota_uses', fn (Blueprint $table) => $table->dropColumn('absent'));
        Schema::table('classroom_sessions', function (Blueprint $table) {
            $table->dropIndex(['quota_outcome', 'status']);
            $table->dropColumn('quota_outcome');
        });
    }
};
