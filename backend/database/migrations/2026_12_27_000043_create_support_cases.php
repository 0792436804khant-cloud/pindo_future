<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // A complaint about one receipt (order_id), or a question to the support team (no order).
        Schema::create('support_cases', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $table->foreignId('order_id')->nullable()->constrained('orders')->cascadeOnDelete();
            $table->string('category', 40);
            $table->string('status', 20)->default('open');
            $table->string('waiting_on', 10)->default('staff');
            $table->timestamp('waiting_since')->nullable();
            $table->string('decision', 20)->nullable();
            $table->text('decision_note')->nullable();
            $table->decimal('refund_amount', 10, 2)->nullable();
            $table->string('refund_reference', 100)->nullable();
            $table->unsignedSmallInteger('added_days')->default(0);
            $table->unsignedSmallInteger('added_sessions')->default(0);
            $table->foreignId('resolved_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('resolved_at')->nullable();
            $table->timestamps();

            $table->index(['status', 'waiting_on', 'waiting_since']);
            $table->index(['user_id', 'status']);
            $table->index(['order_id', 'status']);
        });

        // The conversation with the administration, about a case or about a report.
        Schema::create('case_messages', function (Blueprint $table) {
            $table->id();
            $table->foreignId('support_case_id')->nullable()->constrained('support_cases')->cascadeOnDelete();
            $table->foreignId('content_report_id')->nullable()->constrained('content_reports')->cascadeOnDelete();
            $table->foreignId('sender_id')->nullable()->constrained('users')->nullOnDelete();
            $table->boolean('from_staff')->default(false);
            $table->text('body')->nullable();
            $table->string('image_path')->nullable();
            $table->timestamps();

            $table->index(['support_case_id', 'id']);
            $table->index(['content_report_id', 'id']);
        });

        Schema::table('orders', function (Blueprint $table) {
            $table->timestamp('decided_at')->nullable()->after('review_alerted_at');
            // What the reviewer read on the receipt itself, whatever the student typed.
            $table->decimal('verified_amount', 10, 2)->nullable()->after('decided_at');
            $table->unsignedSmallInteger('credited_days')->default(0)->after('verified_amount');
            $table->decimal('refunded_amount', 10, 2)->default(0)->after('credited_days');
        });
        DB::table('orders')->where('status', 'completed')->update(['decided_at' => DB::raw('coalesce(paid_at, updated_at)')]);
        DB::table('orders')->whereIn('status', ['failed', 'refunded'])->update(['decided_at' => DB::raw('updated_at')]);

        // Deleting the reported message used to delete the report with it.
        Schema::table('content_reports', function (Blueprint $table) {
            $table->dropForeign(['classroom_message_id']);
        });
        Schema::table('content_reports', function (Blueprint $table) {
            $table->foreign('classroom_message_id')->references('id')->on('classroom_messages')->nullOnDelete();
            $table->foreignId('cohort_chat_message_id')->nullable()->constrained('cohort_chat_messages')->nullOnDelete();
            $table->text('reported_text')->nullable();
        });

        $this->earningStatuses(['available', 'pending', 'paid_out', 'held']);
    }

    public function down(): void
    {
        DB::table('teacher_earnings')->where('status', 'held')->update(['status' => 'available']);
        $this->earningStatuses(['available', 'pending', 'paid_out']);

        Schema::dropIfExists('case_messages');
        Schema::dropIfExists('support_cases');
        Schema::table('content_reports', function (Blueprint $table) {
            $table->dropForeign(['cohort_chat_message_id']);
            $table->dropForeign(['classroom_message_id']);
        });
        Schema::table('content_reports', function (Blueprint $table) {
            $table->dropColumn(['cohort_chat_message_id', 'reported_text']);
            $table->foreign('classroom_message_id')->references('id')->on('classroom_messages')->cascadeOnDelete();
        });
        Schema::table('orders', fn (Blueprint $table) => $table->dropColumn(['decided_at', 'verified_amount', 'credited_days', 'refunded_amount']));
    }

    /** `held`: money of a receipt with an open complaint; it cannot be withdrawn until the answer. */
    private function earningStatuses(array $statuses): void
    {
        $list = "'" . implode("', '", $statuses) . "'";
        $driver = DB::getDriverName();
        if ($driver === 'pgsql') {
            DB::statement('ALTER TABLE teacher_earnings DROP CONSTRAINT IF EXISTS teacher_earnings_status_check');
            DB::statement("ALTER TABLE teacher_earnings ADD CONSTRAINT teacher_earnings_status_check CHECK (status IN ({$list}))");
        } elseif ($driver === 'mysql' || $driver === 'mariadb') {
            DB::statement("ALTER TABLE teacher_earnings MODIFY status ENUM({$list}) NOT NULL DEFAULT 'available'");
        } else {
            // SQLite (tests): rebuild the column without the CHECK list.
            Schema::table('teacher_earnings', fn (Blueprint $table) => $table->string('status', 20)->default('available')->change());
        }
    }
};
