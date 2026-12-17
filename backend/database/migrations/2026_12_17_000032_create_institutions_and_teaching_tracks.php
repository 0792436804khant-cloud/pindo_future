<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Languages & Academies, phase 1: the data model.
 *
 * - Teaching tracks: every cohort and course belongs to a track. `school` (school support, all that
 *   exists today and the default), `languages` (a language and a CEFR level A1–C2) or `academy`
 *   (a non-language skill: programming, design, Quran, music... with a free level).
 * - Institutions: a language school or an academy, owned by an account of the new `institution`
 *   type and approved by the administration from the owner's ID card. Teachers join as members
 *   (several institutions each, and they keep their own cohorts and their school support).
 * - A cohort or course with an institution_id belongs to the institution: its money goes to the
 *   institution (phase 4). Without one it is the teacher's own, as today.
 */
return new class extends Migration
{
    private const ROLES_BEFORE = ['admin', 'teacher', 'student', 'parent', 'staff'];

    public function up(): void
    {
        $this->setUserTypes([...self::ROLES_BEFORE, 'institution']);

        Schema::create('institutions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('owner_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->string('type', 20)->index();                       // language_school | academy
            $table->string('name', 120);
            $table->string('slug', 140)->unique();
            $table->text('description')->nullable();
            $table->unsignedTinyInteger('wilaya')->nullable()->index(); // 1 to 58
            $table->string('city', 80)->nullable();
            $table->string('phone', 30)->nullable();
            $table->string('logo_path')->nullable();
            $table->string('id_document_path')->nullable();             // owner's ID card (private disk)
            $table->string('status', 20)->default('pending')->index();  // pending | approved | rejected | suspended
            $table->foreignId('reviewed_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('reviewed_at')->nullable();
            $table->text('review_note')->nullable();
            $table->timestamps();
        });

        Schema::create('institution_members', function (Blueprint $table) {
            $table->id();
            $table->foreignId('institution_id')->constrained('institutions')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('role', 20)->default('teacher');              // manager | teacher
            $table->string('status', 20)->default('invited')->index();   // invited | active | declined | left | removed
            $table->foreignId('invited_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('invited_at')->nullable();
            $table->timestamp('joined_at')->nullable();
            $table->timestamp('ended_at')->nullable();
            $table->timestamps();

            $table->unique(['institution_id', 'user_id']);
            $table->index(['user_id', 'status']);
        });

        foreach (['study_cohorts', 'courses'] as $tableName) {
            Schema::table($tableName, function (Blueprint $table) {
                $table->string('track', 20)->default('school')->index();
                $table->foreignId('institution_id')->nullable()->constrained('institutions')->nullOnDelete();
                $table->string('language', 10)->nullable()->index();   // ISO 639-1, languages track
                $table->string('cefr_level', 2)->nullable();            // A1..C2, languages track
                $table->string('field', 40)->nullable()->index();       // academy track: programming, design...
                $table->string('level_label', 60)->nullable();          // academy track: free level
            });
        }
    }

    public function down(): void
    {
        foreach (['courses', 'study_cohorts'] as $tableName) {
            Schema::table($tableName, function (Blueprint $table) {
                $table->dropConstrainedForeignId('institution_id');
                $table->dropIndex(['track']);
                $table->dropIndex(['language']);
                $table->dropIndex(['field']);
                $table->dropColumn(['track', 'language', 'cefr_level', 'field', 'level_label']);
            });
        }
        Schema::dropIfExists('institution_members');
        Schema::dropIfExists('institutions');

        // Institution accounts cannot stay once the type is gone.
        DB::table('users')->where('role', 'institution')->delete();
        $this->setUserTypes(self::ROLES_BEFORE);
    }

    /** users.role is a CHECK list in PostgreSQL (see 2026_12_10_000023). */
    private function setUserTypes(array $roles): void
    {
        $list = implode(', ', array_map(fn ($r) => "'{$r}'", $roles));
        $driver = DB::getDriverName();
        if ($driver === 'pgsql') {
            DB::statement('ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check');
            DB::statement("ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ({$list}))");
        } elseif ($driver === 'mysql' || $driver === 'mariadb') {
            DB::statement("ALTER TABLE users MODIFY role ENUM({$list}) NOT NULL DEFAULT 'student'");
        }
        // SQLite (tests): the column is a plain string since 2026_12_10_000023.
    }
};
