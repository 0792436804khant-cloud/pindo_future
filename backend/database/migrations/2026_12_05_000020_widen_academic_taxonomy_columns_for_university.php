<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->string('academic_level', 100)->nullable()->change();
            $table->string('stream', 180)->nullable()->change();
        });

        Schema::table('study_cohorts', function (Blueprint $table) {
            $table->string('academic_level', 100)->change();
            $table->string('stream', 180)->nullable()->change();
            $table->string('subject', 180)->change();
        });
    }

    public function down(): void
    {
        Schema::table('study_cohorts', function (Blueprint $table) {
            $table->string('academic_level', 50)->change();
            $table->string('stream', 100)->nullable()->change();
            $table->string('subject', 255)->change();
        });

        Schema::table('users', function (Blueprint $table) {
            $table->string('academic_level', 50)->nullable()->change();
            $table->string('stream', 100)->nullable()->change();
        });
    }
};
