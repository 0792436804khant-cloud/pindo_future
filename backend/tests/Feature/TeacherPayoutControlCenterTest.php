<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class TeacherPayoutControlCenterTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        Role::firstOrCreate(['name' => Role::ADMIN], ['label' => 'Administrator']);
        Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);
    }

    private function makeUser(string $role, string $name = 'User'): User
    {
        $slug = Str::random(8);

        return User::create([
            'name' => $name,
            'email' => "user.{$slug}@example.com",
            'password' => bcrypt('Password123!'),
            'role' => $role,
            'phone' => '0550123456',
        ]);
    }

    private function seedAvailableEarning(User $teacher, float $netAmount = 5000.0): TeacherEarning
    {
        $student = $this->makeUser(Role::STUDENT, 'تلميذ');
        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج الرياضيات',
            'subject' => 'الرياضيات',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'bundle_price' => 3500,
        ]);
        $order = Order::create([
            'user_id' => $student->id,
            'cohort_id' => $cohort->id,
            'amount' => $netAmount,
            'currency' => 'DZD',
            'status' => Order::STATUS_COMPLETED,
            'payment_method' => 'BaridiMob',
        ]);

        return TeacherEarning::create([
            'teacher_id' => $teacher->id,
            'order_id' => $order->id,
            'cohort_id' => $cohort->id,
            'gross_amount' => $netAmount,
            'platform_fee' => 0,
            'net_amount' => $netAmount,
            'status' => TeacherEarning::STATUS_AVAILABLE,
        ]);
    }

    public function test_teacher_payout_with_ccp_and_bank_reaches_admin_control_center_and_settles(): void
    {
        $admin = $this->makeUser(Role::ADMIN, 'مسؤول المركز');
        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ مهدي');
        $earning = $this->seedAvailableEarning($teacher, 8000.0);

        // 1. Save payout accounts (CCP + Bank)
        $this->actingAs($teacher, 'sanctum')
            ->putJson('/api/v1/teacher/payout-accounts', [
                'ccp_account' => '0023456789 Clé 42',
                'bank_name' => 'BNA - البنك الوطني الجزائري',
                'bank_account_rib' => '00100605030012345678',
                'account_holder_name' => 'مهدي زنير',
                'preferred_method' => 'bank_transfer',
            ])
            ->assertOk()
            ->assertJsonPath('payout_accounts.ccp_account', '0023456789 Clé 42')
            ->assertJsonPath('payout_accounts.bank_name', 'BNA - البنك الوطني الجزائري');

        // 2. Bank transfer without bank_name is rejected
        $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/teacher/payouts/request', [
                'amount' => 4000,
                'payout_method' => 'bank_transfer',
                'bank_account_rib' => '00100605030012345678',
            ])
            ->assertStatus(422);

        // 3. Submit valid bank payout request
        $res = $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/teacher/payouts/request', [
                'amount' => 4000,
                'payout_method' => 'bank_transfer',
                'ccp_account' => '0023456789 Clé 42',
                'bank_name' => 'BNA - البنك الوطني الجزائري',
                'bank_account_rib' => '00100605030012345678',
                'account_holder_name' => 'مهدي زنير',
            ])
            ->assertStatus(201)
            ->assertJsonPath('payout.bank_name', 'BNA - البنك الوطني الجزائري')
            ->assertJsonPath('payout.ccp_account', '0023456789 Clé 42')
            ->assertJsonPath('payout.bank_account_rib', '00100605030012345678');

        $payoutId = $res->json('payout.id');
        $this->assertEquals(TeacherEarning::STATUS_PENDING, $earning->fresh()->status);

        // Admin received notification
        $this->assertTrue(
            AppNotification::where('user_id', $admin->id)
                ->where('type', 'teacher_payout_requested')
                ->exists()
        );

        // 4. Web Admin Control Center telemetry lists the pending payout with CCP + Bank info
        $this->actingAs($admin)
            ->getJson('/admin/api/telemetry')
            ->assertOk()
            ->assertJsonPath('kpis.pending_payouts_count', 1)
            ->assertJsonPath('pending_payouts.0.ccp_account', '0023456789 Clé 42')
            ->assertJsonPath('pending_payouts.0.bank_name', 'BNA - البنك الوطني الجزائري')
            ->assertJsonPath('pending_payouts.0.bank_account_rib', '00100605030012345678');

        // 5. Web Admin approves payout -> marks completed & marks earning paid_out
        $this->actingAs($admin)
            ->postJson("/admin/api/payouts/{$payoutId}/approve")
            ->assertOk();

        $this->assertEquals(TeacherPayout::STATUS_COMPLETED, TeacherPayout::find($payoutId)->status);
        $this->assertEquals(TeacherEarning::STATUS_PAID_OUT, $earning->fresh()->status);
        $this->assertTrue(
            AppNotification::where('user_id', $teacher->id)
                ->where('type', 'payout_completed')
                ->exists()
        );
    }

    public function test_admin_rejecting_payout_restores_teacher_available_earnings(): void
    {
        $admin = $this->makeUser(Role::ADMIN, 'مسؤول المركز');
        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ ياسين');
        $earning = $this->seedAvailableEarning($teacher, 3500.0);

        $res = $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/teacher/payouts/request', [
                'amount' => 3500,
                'payout_method' => 'ccp',
                'ccp_account' => '0099887766 Clé 11',
                'account_holder_name' => 'ياسين',
            ])
            ->assertStatus(201);

        $payoutId = $res->json('payout.id');
        $this->assertEquals(TeacherEarning::STATUS_PENDING, $earning->fresh()->status);

        $this->actingAs($admin)
            ->postJson("/admin/api/payouts/{$payoutId}/reject", [
                'reason' => 'يرجى التأكد من مفتاح CCP.',
            ])
            ->assertOk();

        $this->assertEquals(TeacherPayout::STATUS_REJECTED, TeacherPayout::find($payoutId)->status);
        $this->assertEquals(TeacherEarning::STATUS_AVAILABLE, $earning->fresh()->status);
        $this->assertNull($earning->fresh()->payout_id);
    }

    public function test_partial_payout_keeps_unrequested_remainder_available(): void
    {
        $admin = $this->makeUser(Role::ADMIN, 'مسؤول المركز');
        $teacher = $this->makeUser(Role::TEACHER, 'الأستاذ سمير');
        $this->seedAvailableEarning($teacher, 8000.0);

        $payoutId = $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/teacher/payouts/request', [
                'amount' => 3000,
                'payout_method' => 'ccp',
                'ccp_account' => '0011223344 Clé 55',
            ])
            ->assertStatus(201)
            ->json('payout.id');

        $available = fn () => (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)->sum('net_amount');
        $this->assertEqualsWithDelta(5000.0, $available(), 0.001);
        $this->assertEqualsWithDelta(3000.0, (float) TeacherEarning::where('payout_id', $payoutId)->sum('net_amount'), 0.001);

        // A second request larger than what is left is refused.
        $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/teacher/payouts/request', [
                'amount' => 6000,
                'payout_method' => 'ccp',
                'ccp_account' => '0011223344 Clé 55',
            ])
            ->assertStatus(422);

        $this->actingAs($admin)->postJson("/admin/api/payouts/{$payoutId}/approve")->assertOk();

        $this->assertEqualsWithDelta(3000.0, (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_PAID_OUT)->sum('net_amount'), 0.001);
        $this->assertEqualsWithDelta(5000.0, $available(), 0.001);
        // Total net earned is preserved (no money created or lost by the split).
        $this->assertEqualsWithDelta(8000.0, (float) TeacherEarning::where('teacher_id', $teacher->id)->sum('net_amount'), 0.001);
    }
}
