<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('teacher_payouts', function (Blueprint $table) {
            $table->string('ccp_account', 80)->nullable()->after('destination_account');
            $table->string('bank_name', 120)->nullable()->after('ccp_account');
            $table->string('bank_account_rib', 80)->nullable()->after('bank_name');
            $table->string('account_holder_name', 120)->nullable()->after('bank_account_rib');
            $table->string('rejection_reason', 500)->nullable()->after('account_holder_name');
            $table->string('admin_notes', 500)->nullable()->after('rejection_reason');
        });
    }

    public function down(): void
    {
        Schema::table('teacher_payouts', function (Blueprint $table) {
            $table->dropColumn([
                'ccp_account',
                'bank_name',
                'bank_account_rib',
                'account_holder_name',
                'rejection_reason',
                'admin_notes',
            ]);
        });
    }
};
