<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Languages & Academies, phase 4: the money of an institution's cohort goes to the institution.
 * The earning's teacher_id is then the institution owner's account (who withdraws it through the
 * usual payout flow); institution_id keeps the link for the institution's reports.
 */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('teacher_earnings', function (Blueprint $table) {
            $table->foreignId('institution_id')->nullable()->constrained('institutions')->nullOnDelete();
        });
    }

    public function down(): void
    {
        Schema::table('teacher_earnings', function (Blueprint $table) {
            $table->dropConstrainedForeignId('institution_id');
        });
    }
};
