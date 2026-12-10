<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

/**
 * Admin control center, phase 1 (security foundation) and the data the other phases need.
 *
 * - Staff accounts: a new `staff` user type; staff roles live in the existing roles /
 *   permissions / permission_role / role_user tables (flagged is_staff), each staff member can be
 *   limited to wilayas / academic levels (staff_scopes).
 * - admin_audit_logs: append-only record of every administrative action. The database itself
 *   refuses UPDATE and DELETE on it (trigger), so not even the super admin can rewrite history.
 * - Two-factor authentication (TOTP) columns, account suspension, last activity.
 * - Platform settings (commission rates, dual-approval threshold...), internal notes on users,
 *   known staff devices, view-only impersonation sessions, second approval for large payouts.
 */
return new class extends Migration
{
    public function up(): void
    {
        $this->allowStaffUserType();

        Schema::table('users', function (Blueprint $table) {
            $table->timestamp('suspended_at')->nullable()->index();
            $table->text('suspension_reason')->nullable();
            $table->foreignId('suspended_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('last_active_at')->nullable()->index();
            $table->text('two_factor_secret')->nullable();
            $table->text('two_factor_recovery_codes')->nullable();
            $table->timestamp('two_factor_confirmed_at')->nullable();
        });

        Schema::table('roles', function (Blueprint $table) {
            $table->boolean('is_staff')->default(false)->index();
            $table->boolean('requires_scope')->default(false);
        });

        Schema::table('permissions', function (Blueprint $table) {
            $table->string('group', 40)->nullable()->index();
            $table->boolean('is_super_only')->default(false);
        });

        Schema::create('staff_scopes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->unique()->constrained('users')->cascadeOnDelete();
            $table->json('wilayas')->nullable();          // [25, 43, ...] null = every wilaya
            $table->json('academic_levels')->nullable();  // ['3as_bac', 'cem', ...] null = every level
            $table->timestamps();
        });

        Schema::create('admin_audit_logs', function (Blueprint $table) {
            $table->id();
            // No foreign key on purpose: deleting a user must not rewrite (null) audit rows, which
            // the append-only trigger would refuse. The name is kept as a snapshot instead.
            $table->unsignedBigInteger('actor_id')->nullable();
            $table->string('actor_name')->nullable();
            $table->string('actor_role', 60)->nullable();
            $table->string('permission', 60)->nullable()->index();
            $table->string('action', 80)->index();
            $table->string('subject_type', 60)->nullable();
            $table->unsignedBigInteger('subject_id')->nullable();
            $table->string('subject_label')->nullable();
            $table->json('before')->nullable();
            $table->json('after')->nullable();
            $table->text('reason')->nullable();
            $table->string('ip', 45)->nullable();
            $table->string('user_agent', 255)->nullable();
            $table->string('channel', 20)->default('web'); // web | panel | api | system | webhook
            $table->timestamp('created_at')->useCurrent()->index();

            $table->index(['subject_type', 'subject_id']);
            $table->index(['actor_id', 'created_at']);
        });
        $this->makeAuditLogAppendOnly();

        Schema::create('admin_user_notes', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('author_id')->nullable()->constrained('users')->nullOnDelete();
            $table->text('body');
            $table->timestamps();
        });

        Schema::create('staff_known_devices', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->string('fingerprint', 64);
            $table->string('ip', 45)->nullable();
            $table->string('user_agent', 255)->nullable();
            $table->timestamp('first_seen_at');
            $table->timestamp('last_seen_at');
            $table->unique(['user_id', 'fingerprint']);
        });

        Schema::create('platform_settings', function (Blueprint $table) {
            $table->string('key', 80)->primary();
            $table->json('value')->nullable();
            $table->foreignId('updated_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });

        Schema::create('impersonation_sessions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('admin_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->text('reason');
            $table->string('code_hash', 64)->unique();      // one-time code handed to the web app
            $table->unsignedBigInteger('token_id')->nullable(); // Sanctum token created on exchange
            $table->timestamp('expires_at');
            $table->timestamp('exchanged_at')->nullable();
            $table->timestamp('ended_at')->nullable();
            $table->timestamps();
        });

        Schema::table('teacher_payouts', function (Blueprint $table) {
            $table->foreignId('first_approved_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('first_approved_at')->nullable();
            $table->foreignId('approved_by')->nullable()->constrained('users')->nullOnDelete();
        });

        Schema::table('content_reports', function (Blueprint $table) {
            $table->text('resolution_note')->nullable();
        });
    }

    public function down(): void
    {
        Schema::table('content_reports', fn (Blueprint $t) => $t->dropColumn('resolution_note'));
        Schema::table('teacher_payouts', function (Blueprint $table) {
            $table->dropConstrainedForeignId('first_approved_by');
            $table->dropColumn('first_approved_at');
            $table->dropConstrainedForeignId('approved_by');
        });
        Schema::dropIfExists('impersonation_sessions');
        Schema::dropIfExists('platform_settings');
        Schema::dropIfExists('staff_known_devices');
        Schema::dropIfExists('admin_user_notes');
        if (DB::getDriverName() === 'pgsql') {
            DB::statement('DROP TRIGGER IF EXISTS admin_audit_logs_append_only ON admin_audit_logs');
            DB::statement('DROP FUNCTION IF EXISTS admin_audit_logs_reject_change()');
        }
        Schema::dropIfExists('admin_audit_logs');
        Schema::dropIfExists('staff_scopes');
        Schema::table('permissions', fn (Blueprint $t) => $t->dropColumn(['group', 'is_super_only']));
        Schema::table('roles', fn (Blueprint $t) => $t->dropColumn(['is_staff', 'requires_scope']));
        Schema::table('users', function (Blueprint $table) {
            $table->dropConstrainedForeignId('suspended_by');
            $table->dropColumn([
                'suspended_at', 'suspension_reason', 'last_active_at',
                'two_factor_secret', 'two_factor_recovery_codes', 'two_factor_confirmed_at',
            ]);
        });
    }

    /** users.role was created as enum(admin, teacher, student, parent): add `staff`. */
    private function allowStaffUserType(): void
    {
        $driver = DB::getDriverName();
        if ($driver === 'pgsql') {
            DB::statement('ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check');
            DB::statement("ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ('admin', 'teacher', 'student', 'parent', 'staff'))");
        } elseif ($driver === 'mysql' || $driver === 'mariadb') {
            DB::statement("ALTER TABLE users MODIFY role ENUM('admin', 'teacher', 'student', 'parent', 'staff') NOT NULL DEFAULT 'student'");
        } else {
            // SQLite (tests): rebuild the column without the CHECK list.
            Schema::table('users', fn (Blueprint $t) => $t->string('role', 20)->default('student')->change());
        }
    }

    private function makeAuditLogAppendOnly(): void
    {
        $driver = DB::getDriverName();
        if ($driver === 'pgsql') {
            DB::unprepared(<<<'SQL'
                CREATE OR REPLACE FUNCTION admin_audit_logs_reject_change() RETURNS trigger AS $$
                BEGIN
                    RAISE EXCEPTION 'admin_audit_logs is append-only';
                END;
                $$ LANGUAGE plpgsql;
                CREATE TRIGGER admin_audit_logs_append_only
                    BEFORE UPDATE OR DELETE ON admin_audit_logs
                    FOR EACH ROW EXECUTE FUNCTION admin_audit_logs_reject_change();
            SQL);
        } elseif ($driver === 'sqlite') {
            DB::unprepared("CREATE TRIGGER admin_audit_logs_no_update BEFORE UPDATE ON admin_audit_logs BEGIN SELECT RAISE(ABORT, 'admin_audit_logs is append-only'); END;");
            DB::unprepared("CREATE TRIGGER admin_audit_logs_no_delete BEFORE DELETE ON admin_audit_logs BEGIN SELECT RAISE(ABORT, 'admin_audit_logs is append-only'); END;");
        }
    }
};
