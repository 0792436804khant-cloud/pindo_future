<?php

namespace Tests\Feature\Control;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\LiveAlert;
use App\Models\Order;
use App\Models\ParentStudent;
use App\Models\Permission;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\BroadcastService;
use App\Services\Admin\GeoStatsService;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\PlatformSettings;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Admin\StaffAccountService;
use App\Services\Admin\TeacherReviewService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class ControlCenterOperationsTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
    }

    private function payout(float $amount): TeacherPayout
    {
        return TeacherPayout::create([
            'teacher_id' => $this->makeUser('teacher')->id, 'amount' => $amount, 'currency' => 'DZD',
            'status' => TeacherPayout::STATUS_REQUESTED, 'payout_method' => 'BaridiMob', 'destination_account' => '00799999000123456789',
        ]);
    }

    /* ---------------------------------------------------------------- finance */

    public function test_small_payout_is_completed_by_one_approver(): void
    {
        $result = app(PayoutReviewService::class)->approve($this->payout(12000), $this->superAdmin());

        $this->assertSame('completed', $result['status']);
        $this->assertSame(TeacherPayout::STATUS_COMPLETED, $result['payout']->status);
    }

    public function test_large_payout_needs_two_different_people(): void
    {
        $payout = $this->payout(80000);
        $finance = $this->staff(['finance']);
        $service = app(PayoutReviewService::class);

        $this->assertSame('awaiting_second', $service->approve($payout, $finance)['status']);
        $this->assertSame(TeacherPayout::STATUS_PROCESSING, $payout->fresh()->status);

        try {
            $service->approve($payout->fresh(), $finance);
            $this->fail('The same person cannot give the second approval.');
        } catch (AdminActionException $e) {
            $this->assertSame(403, $e->status);
        }

        $this->assertSame('completed', $service->approve($payout->fresh(), $this->superAdmin())['status']);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'payout.first_approval', 'actor_id' => $finance->id]);
    }

    public function test_threshold_follows_platform_settings(): void
    {
        app(PlatformSettings::class)->set('payouts.dual_approval_threshold', 10000, $this->superAdmin());

        $this->assertTrue(app(PayoutReviewService::class)->needsSecondApproval($this->payout(12000)));
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'settings.updated']);
    }

    public function test_payout_account_is_masked_for_viewers(): void
    {
        $masked = PayoutReviewService::maskAccount('00799999000123456789');
        $this->assertStringEndsWith('6789', $masked);
        $this->assertStringNotContainsString('0079999900012345', $masked);
    }

    public function test_receipt_approval_activates_the_cohort_once_and_flags_duplicates(): void
    {
        $teacher = $this->makeUser('teacher', ['is_verified' => true]);
        $student = $this->makeUser('student');
        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id, 'name' => 'فوج', 'subject' => 'الرياضيات', 'academic_level' => '3AS',
            'included_sessions_count' => 4, 'is_active' => true, 'monthly_price' => 2000,
        ]);
        $make = fn (string $n) => Order::create([
            'order_number' => $n, 'user_id' => $student->id, 'cohort_id' => $cohort->id, 'package_type' => 'live',
            'amount' => 2000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob', 'tx_reference' => 'TX-777',
        ]);
        $order = $make('ORD-A');
        $copy = $make('ORD-B');
        $service = app(ReceiptReviewService::class);

        $this->assertTrue($service->duplicatesOf($order)->contains('id', $copy->id));

        $admin = $this->superAdmin();
        $this->assertSame('approved', $service->approve($order, $admin)['status']);
        $this->assertSame('already', $service->approve($order->fresh(), $admin)['status']);
        $this->assertSame(1, TeacherEarning::where('order_id', $order->id)->count());
        $this->assertDatabaseHas('cohort_members', ['cohort_id' => $cohort->id, 'student_id' => $student->id, 'status' => 'active']);

        $service->reject($copy, 'وصل مكرر لنفس العملية', $admin);
        $this->assertSame(Order::STATUS_FAILED, $copy->fresh()->status);
    }

    public function test_commission_rate_comes_from_settings(): void
    {
        $cohort = new StudyCohort;
        $this->assertSame(0.15, $cohort->liveFeeRate());

        app(PlatformSettings::class)->set('commission.live_rate', 0.12, $this->superAdmin());
        $this->assertSame(0.12, $cohort->liveFeeRate());
    }

    /* ---------------------------------------------------------------- teachers */

    public function test_teacher_rejection_needs_a_reason_and_is_audited(): void
    {
        $teacher = $this->makeUser('teacher', ['verification_status' => 'pending']);
        $service = app(TeacherReviewService::class);
        $admin = $this->superAdmin();

        try {
            $service->reject($teacher, '', $admin);
            $this->fail('A reason is required.');
        } catch (AdminActionException) {
        }

        $service->approve($teacher, $admin);
        $this->assertTrue((bool) $teacher->fresh()->is_verified);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'teacher.approved', 'subject_id' => $teacher->id]);
    }

    /* ---------------------------------------------------------------- staff & roles */

    public function test_super_admin_creates_staff_with_roles_and_scope(): void
    {
        $result = app(StaffAccountService::class)->create([
            'name' => 'مشرف قسنطينة', 'email' => 'Constantine@PindoFuture.test',
            'staff_roles' => [Role::where('name', 'regional_supervisor')->value('id')],
            'scope_wilayas' => [25], 'scope_levels' => ['3AS'],
        ], $this->superAdmin());

        $staff = $result['user']->fresh();
        $this->assertSame('staff', $staff->role);
        $this->assertSame('constantine@pindofuture.test', $staff->email);
        $this->assertSame([25], $staff->scopedWilayas());
        $this->assertTrue($staff->hasAdminPermission('teachers.view'));
        $this->assertGreaterThanOrEqual(14, strlen($result['password']));
    }

    public function test_regional_role_requires_a_wilaya(): void
    {
        $this->expectException(AdminActionException::class);
        app(StaffAccountService::class)->create([
            'name' => 'بلا نطاق', 'email' => 'noscope@pindofuture.test',
            'staff_roles' => [Role::where('name', 'regional_supervisor')->value('id')],
        ], $this->superAdmin());
    }

    public function test_only_super_admin_manages_staff(): void
    {
        $this->expectException(AdminActionException::class);
        app(StaffAccountService::class)->create(['name' => 'x', 'email' => 'x@pindofuture.test'], $this->staff(['operations_manager']));
    }

    public function test_custom_role_drops_super_only_permissions(): void
    {
        $role = app(StaffAccountService::class)->saveRole(null, ['name' => 'night_shift', 'label' => 'المناوبة الليلية'],
            ['live.view', 'live.kick', 'roles.manage', 'settings.manage', 'not.a.permission'], $this->superAdmin());

        $this->assertEqualsCanonicalizing(['live.view', 'live.kick'], $role->permissions()->pluck('name')->all());
        $this->assertTrue($role->is_staff);
    }

    /* ---------------------------------------------------------------- broadcast & geo */

    public function test_broadcast_reaches_only_the_chosen_audience(): void
    {
        $this->makeUser('student', ['wilaya' => 25, 'academic_level' => 'السنة الثالثة ثانوي']);
        $this->makeUser('student', ['wilaya' => 16, 'academic_level' => 'السنة الثالثة ثانوي']);
        $this->makeUser('teacher', ['wilaya' => 25]);
        $service = app(BroadcastService::class);
        $admin = $this->superAdmin();

        $audience = ['roles' => ['student'], 'wilayas' => [25]];
        $this->assertSame(1, $service->count($audience, $admin));
        $this->assertSame(1, $service->send($audience, 'تنبيه', 'تذكير بموعد الامتحان التجريبي', $admin));
        $this->assertSame(1, AppNotification::where('type', BroadcastService::TYPE)->count());

        // A regional supervisor cannot reach outside their wilayas.
        $supervisor = $this->staff(['regional_supervisor'], [16], email: 'rs@pindofuture.test');
        $this->assertSame(0, $service->count(['roles' => ['student'], 'wilayas' => [25]], $supervisor));
    }

    public function test_a_message_to_a_cohort_reaches_every_member_whatever_their_wilaya(): void
    {
        $teacher = $this->makeUser('teacher', ['wilaya' => 25]);
        $cohort = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'تلت', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true]);
        $join = fn (User $s, string $status) => CohortMember::create(['cohort_id' => $cohort->id, 'student_id' => $s->id, 'status' => $status]);
        $member = $this->makeUser('student', ['wilaya' => null]);
        $join($member, 'active');
        $join($this->makeUser('student', ['wilaya' => 16]), 'active');
        $join($this->makeUser('student', ['wilaya' => 25]), 'suspended');
        $parent = $this->makeUser('parent');
        ParentStudent::create(['parent_id' => $parent->id, 'student_id' => $member->id, 'status' => 'active']);
        $service = app(BroadcastService::class);
        $admin = $this->superAdmin();

        $audience = ['wilayas' => [25], 'levels' => ['3as'], 'cohort_id' => $cohort->id];
        $this->assertSame(2, $service->count(['roles' => ['student']] + $audience, $admin));
        $this->assertSame(4, $service->count(['roles' => ['student', 'teacher', 'parent']] + $audience, $admin));
        $this->assertSame(2, $service->send(['roles' => ['student']] + $audience, 'شكرا', 'شكرا لكم جميعا', $admin));
        $this->assertSame(1, $member->appNotifications()->where('type', BroadcastService::TYPE)->count());

        // Without a cohort, the panel says how many people the wilaya leaves out.
        $this->assertSame(1, $service->withoutWilaya(['roles' => ['student'], 'wilayas' => [25]], $admin));
    }

    public function test_small_student_groups_are_hidden_on_the_map(): void
    {
        foreach (range(1, GeoStatsService::K_MIN) as $i) {
            $this->makeUser('student', ['wilaya' => 25]);
        }
        $this->makeUser('student', ['wilaya' => 16]);

        $stats = app(GeoStatsService::class)->studentsByWilaya();
        $this->assertSame(GeoStatsService::K_MIN, $stats['by_wilaya'][25]);
        $this->assertArrayNotHasKey(16, $stats['by_wilaya']);
        $this->assertSame(1, $stats['other']);
    }

    /* ---------------------------------------------------------------- live ops */

    public function test_scan_raises_and_resolves_not_started_alerts(): void
    {
        $teacher = $this->makeUser('teacher');
        $session = ClassroomSession::create([
            'session_id' => (string) Str::uuid(), 'user_id' => $teacher->id, 'title' => 'حصة متأخرة',
            'status' => ClassroomSession::STATUS_SCHEDULED, 'scheduled_at' => now()->subMinutes(20),
        ]);
        $live = app(LiveOpsService::class);

        $this->assertGreaterThanOrEqual(1, $live->scan());
        $live->scan(); // no duplicate alert
        $this->assertSame(1, LiveAlert::open()->where('type', LiveAlert::NOT_STARTED)->count());

        $session->forceFill(['status' => ClassroomSession::STATUS_ENDED, 'ended_at' => now()])->save();
        $live->scan();
        $this->assertSame(0, LiveAlert::open()->count());
    }

    public function test_scan_command_runs(): void
    {
        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
    }
}
