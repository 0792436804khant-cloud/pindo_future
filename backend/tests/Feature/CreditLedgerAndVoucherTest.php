<?php

namespace Tests\Feature;

use App\Models\Course;
use App\Models\CreditLedger;
use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class CreditLedgerAndVoucherTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();
        config(['payments.voucher_codes' => ['PINDO2026']]);
    }

    public function test_voucher_redemption_enrolls_student_and_credits_sessions(): void
    {
        $student = User::where('role', Role::STUDENT)->first();
        $course = Course::published()->first();

        $response = $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/checkout/voucher/{$course->id}", [
                'voucher_code' => 'PINDO2026',
            ]);

        $response->assertStatus(201)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('receipt.payment_method', 'activation_voucher');

        $this->assertDatabaseHas('credit_ledgers', [
            'student_id' => $student->id,
            'type' => 'credit_purchase',
            'credits_amount' => 4,
            'balance_after' => 4,
        ]);

        // Verify /api/v1/student/credits reflects the new balance
        $creditsResponse = $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/student/credits');

        $creditsResponse->assertStatus(200)
            ->assertJsonPath('data.available_credits', 4)
            ->assertJsonCount(1, 'data.transactions');
    }

    public function test_unissued_voucher_code_is_rejected_and_grants_nothing(): void
    {
        $student = User::where('role', Role::STUDENT)->first();
        $course = Course::published()->first();

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/checkout/voucher/{$course->id}", ['voucher_code' => 'ABCD'])
            ->assertStatus(422);

        $this->assertDatabaseMissing('orders', [
            'user_id' => $student->id,
            'course_id' => $course->id,
            'payment_method' => 'activation_voucher',
        ]);
        $this->assertDatabaseMissing('teacher_earnings', ['course_id' => $course->id, 'gross_amount' => $course->price, 'platform_fee' => 0]);
    }

    public function test_voucher_cannot_be_redeemed_twice_for_same_course(): void
    {
        $student = User::where('role', Role::STUDENT)->first();
        $course = Course::published()->first();

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/checkout/voucher/{$course->id}", ['voucher_code' => 'pindo2026'])
            ->assertStatus(201);

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/checkout/voucher/{$course->id}", ['voucher_code' => 'PINDO2026'])
            ->assertStatus(422);
    }

    public function test_card_simulator_is_disabled_by_default(): void
    {
        $student = User::where('role', Role::STUDENT)->first();
        $course = Course::published()->first();
        $ordersBefore = \App\Models\Order::count();

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/checkout/charge/{$course->id}", [
                'card_number' => '4242424242424242',
                'exp_month' => 12,
                'exp_year' => 2030,
                'cvc' => '123',
                'cardholder_name' => 'Test',
            ])
            ->assertStatus(422)
            ->assertJsonPath('card_payments_enabled', false);

        $this->assertSame($ordersBefore, \App\Models\Order::count());
    }
}
