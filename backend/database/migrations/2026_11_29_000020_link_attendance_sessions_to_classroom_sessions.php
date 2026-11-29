<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        if (Schema::hasTable('cohort_attendance_sessions')) {
            Schema::table('cohort_attendance_sessions', function (Blueprint $table) {
                if (! Schema::hasColumn('cohort_attendance_sessions', 'classroom_session_id')) {
                    $table->foreignId('classroom_session_id')
                        ->nullable()
                        ->after('cohort_id')
                        ->constrained('classroom_sessions')
                        ->nullOnDelete();
                }
                if (! Schema::hasColumn('cohort_attendance_sessions', 'session_number')) {
                    $table->unsignedInteger('session_number')->nullable()->after('label');
                }
                if (! Schema::hasColumn('cohort_attendance_sessions', 'session_category')) {
                    $table->string('session_category', 30)->default('regular')->after('session_number');
                }
                if (! Schema::hasColumn('cohort_attendance_sessions', 'extra_price_dzd')) {
                    $table->decimal('extra_price_dzd', 10, 2)->default(0.00)->after('session_category');
                }
                if (! Schema::hasColumn('cohort_attendance_sessions', 'scheduled_at')) {
                    $table->timestamp('scheduled_at')->nullable()->after('session_date');
                }
            });
        }
    }

    public function down(): void
    {
        if (Schema::hasTable('cohort_attendance_sessions')) {
            Schema::table('cohort_attendance_sessions', function (Blueprint $table) {
                if (Schema::hasColumn('cohort_attendance_sessions', 'classroom_session_id')) {
                    $table->dropConstrainedForeignId('classroom_session_id');
                }
                $cols = array_filter([
                    'session_number',
                    'session_category',
                    'extra_price_dzd',
                    'scheduled_at',
                ], fn ($col) => Schema::hasColumn('cohort_attendance_sessions', $col));
                if (! empty($cols)) {
                    $table->dropColumn($cols);
                }
            });
        }
    }
};
