<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // What the student read on the receipt. Empty for receipts sent by older apps.
        Schema::table('orders', function (Blueprint $table) {
            $table->string('sender_account', 20)->nullable()->after('tx_reference');
            $table->string('sender_ccp', 10)->nullable()->index()->after('sender_account');
            $table->string('sender_name', 120)->nullable()->after('sender_ccp');
            $table->decimal('paid_amount', 10, 2)->nullable()->after('sender_name');
            $table->date('transfer_date')->nullable()->after('paid_amount');
            $table->string('destination_account', 20)->nullable()->after('transfer_date');
            $table->timestamp('review_due_at')->nullable()->index()->after('destination_account');
            $table->timestamp('review_alerted_at')->nullable()->after('review_due_at');
        });

        // Receipts already waiting keep the deadline their students were told.
        $setting = DB::table('platform_settings')->where('key', 'payments.review_eta_hours')->value('value');
        $hours = (int) (json_decode((string) $setting, true)['v'] ?? 24);
        DB::table('orders')->where('status', 'pending')->whereNotNull('receipt_image_path')->orderBy('id')
            ->each(fn (object $row) => DB::table('orders')->where('id', $row->id)
                ->update(['review_due_at' => Carbon::parse($row->created_at)->addHours($hours)]));
    }

    public function down(): void
    {
        Schema::table('orders', function (Blueprint $table) {
            $table->dropIndex(['sender_ccp']);
            $table->dropIndex(['review_due_at']);
        });
        Schema::table('orders', fn (Blueprint $table) => $table->dropColumn([
            'sender_account', 'sender_ccp', 'sender_name', 'paid_amount', 'transfer_date', 'destination_account', 'review_due_at', 'review_alerted_at',
        ]));
    }
};
