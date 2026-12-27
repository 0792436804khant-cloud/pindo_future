<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Free offers (price 0): the administration agrees first, then students enter by a request that the
 * teacher or the institution accepts.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('study_cohorts', function (Blueprint $table) {
            // null: nothing is free here. Otherwise pending | terms | approved | rejected.
            $table->string('free_status', 12)->nullable()->index();
            $table->unsignedInteger('free_max_students')->nullable();
            $table->date('free_until')->nullable();
        });

        Schema::create('cohort_free_agreements', function (Blueprint $table) {
            $table->id();
            $table->foreignId('cohort_id')->constrained('study_cohorts')->cascadeOnDelete();
            $table->foreignId('requested_by')->nullable()->constrained('users')->nullOnDelete();
            $table->string('status', 12)->default('pending');
            $table->json('packages');
            $table->text('owner_note')->nullable();
            // What the administration asks for; the owner accepts it before the cohort opens.
            $table->text('terms')->nullable();
            $table->unsignedInteger('max_students')->nullable();
            $table->date('until')->nullable();
            $table->text('review_note')->nullable();
            $table->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('reviewed_at')->nullable();
            $table->foreignId('accepted_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('accepted_at')->nullable();
            $table->timestamps();

            $table->index(['cohort_id', 'status']);
        });

        Schema::create('cohort_join_requests', function (Blueprint $table) {
            $table->id();
            $table->foreignId('cohort_id')->constrained('study_cohorts')->cascadeOnDelete();
            $table->foreignId('student_id')->constrained('users')->cascadeOnDelete();
            $table->string('package_type', 20);
            $table->string('message', 300)->nullable();
            $table->string('status', 12)->default('pending');
            $table->string('reason', 300)->nullable();
            $table->foreignId('decided_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('decided_at')->nullable();
            $table->timestamps();

            $table->index(['cohort_id', 'status']);
            $table->index(['student_id', 'status']);
        });
        if (in_array(DB::getDriverName(), ['pgsql', 'sqlite'], true)) {
            // One open request per student and cohort, even when the button is pressed twice.
            DB::statement("create unique index cohort_join_requests_one_pending on cohort_join_requests (cohort_id, student_id) where status = 'pending'");
        }

        $this->reviewExistingFreeCohorts();
    }

    /** They wait for the administration like new ones; the students already inside stay. */
    private function reviewExistingFreeCohorts(): void
    {
        $offers = [
            'live_only' => ['sells_live', 'live_sessions_price'],
            'library_only' => ['sells_library', 'library_price'],
            'full_bundle' => ['sells_bundle', 'bundle_price'],
        ];
        DB::table('study_cohorts')->orderBy('id')->get()->each(function (object $cohort) use ($offers) {
            $sold = array_filter($offers, fn (array $columns) => (bool) $cohort->{$columns[0]});
            $free = array_keys(array_filter($sold, fn (array $columns) => (float) $cohort->{$columns[1]} <= 0));
            if ($free === []) {
                return;
            }
            DB::table('study_cohorts')->where('id', $cohort->id)->update(['free_status' => 'pending']);
            DB::table('cohort_free_agreements')->insert([
                'cohort_id' => $cohort->id,
                'requested_by' => $cohort->teacher_id,
                'status' => 'pending',
                'packages' => json_encode($free),
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            // Nobody renews something free: no end and no limit of classes (quota 0).
            DB::table('cohort_members')
                ->where('cohort_id', $cohort->id)->where('status', 'active')
                ->whereIn('package_type', $free)
                ->where(fn ($q) => $q->whereNull('price_paid_dzd')->orWhere('price_paid_dzd', '<=', 0))
                ->update(['ends_at' => null, 'sessions_quota' => 0]);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('cohort_join_requests');
        Schema::dropIfExists('cohort_free_agreements');
        Schema::table('study_cohorts', function (Blueprint $table) {
            $table->dropIndex(['free_status']);
        });
        Schema::table('study_cohorts', fn (Blueprint $table) => $table->dropColumn(['free_status', 'free_max_students', 'free_until']));
    }
};
