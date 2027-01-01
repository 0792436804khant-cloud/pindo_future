<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Renewal notices of a subscription: one per kind and cycle, so nobody is told the same twice.
     * A row waits (sent_at null) for the daytime, or for a receipt that is still under review.
     */
    public function up(): void
    {
        Schema::create('subscription_notices', function (Blueprint $table) {
            $table->id();
            $table->foreignId('cohort_member_id')->constrained('cohort_members')->cascadeOnDelete();
            $table->string('kind', 30);
            $table->string('cycle', 40);
            $table->timestamp('sent_at')->nullable();
            $table->timestamps();

            $table->unique(['cohort_member_id', 'kind', 'cycle']);
            $table->index('sent_at');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('subscription_notices');
    }
};
