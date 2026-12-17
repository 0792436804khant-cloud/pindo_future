<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/** Several photos for one profile entry (a student's result with the certificate, the ceremony...). */
return new class extends Migration
{
    public function up(): void
    {
        Schema::table('profile_items', function (Blueprint $table) {
            $table->json('photo_paths')->nullable()->after('file_name');
        });
    }

    public function down(): void
    {
        Schema::table('profile_items', function (Blueprint $table) {
            $table->dropColumn('photo_paths');
        });
    }
};
