<?php

use App\Support\CohortOffers;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Each offer of a cohort is sold or not, with its own price.
        Schema::table('study_cohorts', function (Blueprint $table) {
            $table->boolean('sells_live')->default(false)->after('monthly_price');
            $table->boolean('sells_library')->default(false)->after('live_sessions_price');
            $table->boolean('sells_bundle')->default(false)->after('library_price');
            $table->json('previous_offers')->nullable()->after('bundle_price');
        });

        // One order can pay for a single extra session.
        Schema::table('orders', function (Blueprint $table) {
            $table->foreignId('classroom_session_id')->nullable()->after('cohort_id')->constrained('classroom_sessions')->nullOnDelete();
        });

        // Existing cohorts: the offers students could really buy until now.
        DB::table('study_cohorts')->orderBy('id')->each(function (object $row) {
            $offers = CohortOffers::fromLegacyPrices(
                (float) $row->monthly_price,
                (float) $row->live_sessions_price,
                (float) $row->library_price,
                (float) $row->bundle_price,
                (bool) $row->include_library,
            );
            $main = collect(['bundle' => 'bundle_price', 'live' => 'live_sessions_price', 'library' => 'library_price'])
                ->first(fn ($column, $offer) => $offers["sells_{$offer}"]);

            DB::table('study_cohorts')->where('id', $row->id)->update([
                ...$offers,
                'bundle_price' => $offers['sells_bundle'] ? $offers['bundle_price'] : 0,
                'include_library' => $offers['sells_library'] || $offers['sells_bundle'],
                'monthly_price' => $offers[$main],
            ]);
        });

        // Orders and earnings of courses were stored under the default "full bundle" package.
        DB::table('orders')->whereNotNull('course_id')->whereNull('cohort_id')->update(['package_type' => 'course']);
        DB::table('teacher_earnings')->whereNotNull('course_id')->whereNull('cohort_id')->update(['package_type' => 'course']);
    }

    public function down(): void
    {
        Schema::table('orders', fn (Blueprint $table) => $table->dropConstrainedForeignId('classroom_session_id'));
        Schema::table('study_cohorts', fn (Blueprint $table) => $table->dropColumn(['sells_live', 'sells_library', 'sells_bundle', 'previous_offers']));
    }
};
