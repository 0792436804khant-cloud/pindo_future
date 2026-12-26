<?php

namespace Tests\Feature;

use App\Http\Controllers\Control\ExportController;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\CreditLedger;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\ReceiptReviewService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** The student gets exactly what they paid for, and the teacher the share of what was really paid. */
class PaymentIntegrityTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $reviewer;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        Storage::fake('public');
        $this->reviewer = $this->superAdmin();
        config(['streaming.livekit.api_key' => 'test-key', 'streaming.livekit.api_secret' => str_repeat('x', 40), 'streaming.livekit.url' => 'wss://live.test']);
    }

    private function cohort(array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + [
            'teacher_id' => $this->makeUser('teacher')->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'monthly_price' => 3500, 'live_sessions_price' => 2500, 'library_price' => 1500, 'bundle_price' => 3500,
            'include_library' => true, 'included_sessions_count' => 8, 'max_students' => 50,
        ]);
    }

    private function send(User $student, StudyCohort $cohort, string $package = 'full_bundle', array $extra = [])
    {
        return $this->actingAs($student, 'sanctum')->post("/api/v1/student/cohorts/{$cohort->id}/subscribe-receipt", $extra + [
            'receipt' => UploadedFile::fake()->createWithContent('r.pdf', '%PDF-1.4 ' . uniqid('', true)),
            'payment_method' => 'CCP',
            'package_type' => $package,
        ], ['Accept' => 'application/json']);
    }

    private function sent(User $student, StudyCohort $cohort, string $package = 'full_bundle', array $extra = []): Order
    {
        return Order::findOrFail($this->send($student, $cohort, $package, $extra)->assertCreated()->json('data.order_id'));
    }

    private function approve(Order $order, ?string $reason = null): Order
    {
        return app(ReceiptReviewService::class)->approve($order, $this->reviewer, $reason)['order'];
    }

    private function refused(callable $action): string
    {
        try {
            $action();
        } catch (AdminActionException $e) {
            return $e->getMessage();
        }
        $this->fail('The action should have been refused.');
    }

    private function member(User $student): CohortMember
    {
        return CohortMember::where('student_id', $student->id)->sole();
    }

    private function liveClass(StudyCohort $cohort): ClassroomSession
    {
        return ClassroomSession::create(['user_id' => $cohort->teacher_id, 'cohort_id' => $cohort->id, 'title' => 'حصة', 'status' => 'active',
            'started_at' => now(), 'scheduled_at' => now(), 'session_category' => 'regular']);
    }

    public function test_a_price_change_after_payment_does_not_change_the_split(): void
    {
        $cohort = $this->cohort();
        $order = $this->sent($this->makeUser('student'), $cohort);
        $cohort->update(['live_sessions_price' => 9000, 'bundle_price' => 10000, 'included_sessions_count' => 1]);
        $this->approve($order);

        $earning = TeacherEarning::sole();
        $this->assertEquals(3500, $earning->gross_amount);
        $this->assertEquals(525, $earning->platform_fee);       // 15% of 2500 + 10% of 1500
        $this->assertEquals(2975, $earning->net_amount);
        $this->assertSame(8, CohortMember::sole()->sessions_quota);
    }

    public function test_a_receipt_from_before_the_update_never_credits_more_than_was_paid(): void
    {
        $cohort = $this->cohort();
        $order = Order::create(['user_id' => $this->makeUser('student')->id, 'cohort_id' => $cohort->id, 'package_type' => 'full_bundle',
            'amount' => 3500, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'CCP']);
        $cohort->update(['live_sessions_price' => 9000, 'bundle_price' => 10000]);
        $this->approve($order);

        $earning = TeacherEarning::sole();
        $this->assertEquals(3500, $earning->gross_amount);
        $this->assertEquals(3500, $earning->platform_fee + $earning->net_amount);
        $this->assertLessThan(3500, (float) $earning->net_amount);
    }

    public function test_a_library_only_teacher_pays_the_library_rate_and_sells_no_live_sessions(): void
    {
        $teacher = $this->makeUser('teacher');
        $id = $this->actingAs($teacher, 'sanctum')->postJson('/api/v1/teacher/cohorts', [
            'name' => 'مكتبة', 'subject' => 'رياضيات', 'academic_level' => '3AS',
            'live_sessions_price' => 0, 'library_price' => 1000, 'include_library' => true,
        ])->assertCreated()->json('data.id');
        $cohort = StudyCohort::find($id);
        $student = $this->makeUser('student');

        $this->send($student, $cohort, 'live_only')->assertUnprocessable();
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/student/cohorts/{$id}/join", ['package_type' => 'live_only'])->assertUnprocessable();
        foreach (['library_only', 'full_bundle'] as $package) {
            $this->assertEquals(1000, $cohort->resolvePackagePricing($package)['gross_amount']);
            $this->assertEquals(100, $cohort->resolvePackagePricing($package)['platform_fee']);
        }

        $this->approve($this->sent($student, $cohort, 'library_only'));
        $this->assertFalse($this->member($student)->live_access);
        $this->assertTrue($this->member($student)->library_access);
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/sessions/{$this->liveClass($cohort)->session_id}/token")->assertForbidden();
    }

    public function test_cohorts_from_before_separate_prices_keep_their_price(): void
    {
        $cohort = $this->cohort(['monthly_price' => 2000, 'live_sessions_price' => 0, 'library_price' => 0, 'bundle_price' => 0]);

        $this->assertEquals(2000, $cohort->resolvePackagePricing('live_only')['gross_amount']);
        $this->assertEquals(300, $cohort->resolvePackagePricing('full_bundle')['platform_fee']);
        $this->assertTrue($cohort->sellsPackage('live_only'));
    }

    public function test_a_receipt_of_a_deleted_cohort_is_not_approved(): void
    {
        $cohort = $this->cohort();
        $order = $this->sent($this->makeUser('student'), $cohort);
        $cohort->delete();

        $this->assertStringContainsString('حُذف', $this->refused(fn () => $this->approve($order)));
        $this->assertSame('pending', $order->fresh()->status);
        app(ReceiptReviewService::class)->reject($order, 'الفوج حُذف، تواصل معنا', $this->reviewer);
        $this->assertSame('failed', $order->fresh()->status);
    }

    public function test_an_approved_receipt_cannot_be_rejected_from_an_old_page(): void
    {
        $order = $this->sent($this->makeUser('student'), $this->cohort());
        $old = Order::find($order->id);
        $this->approve($order);

        $this->refused(fn () => app(ReceiptReviewService::class)->reject($old, 'سبب واضح للرفض', $this->reviewer));
        $this->assertSame('completed', $order->fresh()->status);
    }

    public function test_a_first_receipt_can_be_rejected_then_sent_again(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort();
        $first = $this->sent($student, $cohort);
        app(ReceiptReviewService::class)->reject($first, 'الوصل غير واضح', $this->reviewer);

        $this->assertSame('cancelled', $this->member($student)->status);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $student->id, 'type' => 'subscription_rejected']);
        $this->approve($this->sent($student, $cohort));
        $this->assertSame('active', $this->member($student)->status);
    }

    public function test_a_paid_out_request_cannot_be_rejected_from_an_old_page(): void
    {
        $payout = TeacherPayout::create(['teacher_id' => $this->makeUser('teacher')->id, 'amount' => 1000, 'currency' => 'DZD', 'status' => 'requested', 'payout_method' => 'ccp', 'destination_account' => '1']);
        $old = TeacherPayout::find($payout->id);
        app(PayoutReviewService::class)->approve($payout, $this->reviewer);

        $this->refused(fn () => app(PayoutReviewService::class)->reject($old, 'سبب واضح للرفض', $this->reviewer));
        $this->assertSame('completed', $payout->fresh()->status);
    }

    public function test_only_one_receipt_waits_per_cohort(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort();
        $this->sent($student, $cohort);

        $this->send($student, $cohort)->assertUnprocessable()->assertJsonPath('receipt_pending', true);
        $this->assertSame(1, Order::count());
        $this->assertCount(1, Storage::disk('public')->files('receipts'));
        $this->sent($student, $this->cohort());
    }

    public function test_the_list_of_payments_shows_cohorts_and_deleted_ones(): void
    {
        $student = $this->makeUser('student');
        $deleted = $this->cohort();
        $this->sent($student, $this->cohort(['name' => 'فوج النخبة']));
        $this->sent($student, $deleted);
        $deleted->delete();

        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/orders')->assertOk()->assertJsonCount(2, 'data')
            ->assertJsonFragment(['title' => 'فوج النخبة'])->assertJsonFragment(['title' => 'فوج أو دورة محذوفة']);
    }

    public function test_a_full_cohort_accepts_no_more_students_but_renews_its_own(): void
    {
        $cohort = $this->cohort(['max_students' => 1]);
        [$a, $b] = [$this->makeUser('student'), $this->makeUser('student')];
        [$first, $second] = [$this->sent($a, $cohort), $this->sent($b, $cohort)];
        $this->approve($first);

        $this->assertStringContainsString('ممتلئ', $this->refused(fn () => $this->approve($second)));
        $this->approve($this->sent($a, $cohort));
        $this->assertSame(1, $cohort->fresh()->enrolled_count);
        $cohort->update(['max_students' => 2]);
        $this->approve($second);
        $this->assertSame(2, $cohort->fresh()->enrolled_count);
    }

    public function test_an_early_renewal_keeps_the_days_and_sessions_left(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort();
        $start = now();
        $this->approve($this->sent($student, $cohort));
        $this->travel(20)->days();
        $renewed = $this->approve($this->sent($student, $cohort));

        $this->assertEquals(60, round($start->diffInDays($this->member($student)->ends_at)));
        $this->assertTrue($renewed->subscription_ends_at->equalTo($this->member($student)->ends_at));
        $this->assertSame(16, $this->member($student)->sessions_quota);
    }

    public function test_renewing_with_the_library_only_buys_no_live_sessions(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort(['included_sessions_count' => 1]);
        $this->approve($this->sent($student, $cohort));
        // One paid session is left: it can still be used after the renewal, and nothing more.
        $this->approve($this->sent($student, $cohort, 'library_only'));
        $this->assertSame(1, $this->member($student)->sessions_quota);

        $this->actingAs($student, 'sanctum');
        $this->postJson("/api/v1/sessions/{$this->liveClass($cohort)->session_id}/token")->assertOk();
        $this->postJson("/api/v1/sessions/{$this->liveClass($cohort)->session_id}/token")->assertForbidden();

        $this->approve($this->sent($student, $cohort, 'library_only'));
        $this->assertFalse($this->member($student)->live_access);
        $this->assertTrue($this->member($student)->hasLibraryNow());

        $this->approve($this->sent($student, $cohort, 'live_only'));
        $this->assertSame([1, 0], [$this->member($student)->sessions_quota, $this->member($student)->sessions_attended]);
    }

    public function test_renewing_with_live_sessions_only_ends_the_library_on_its_own_date(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort();
        $this->approve($this->sent($student, $cohort));
        $this->travel(20)->days();
        $this->approve($this->sent($student, $cohort, 'live_only'));

        $this->assertTrue($this->member($student)->hasLibraryNow());
        $this->travel(11)->days();
        $this->assertFalse($this->member($student)->hasLibraryNow());
        $this->actingAs($student, 'sanctum')->getJson("/api/v1/student/cohorts/{$cohort->id}/library")->assertJsonPath('is_subscribed', false);
        $this->artisan('pindo:expire-subscriptions');
        $this->assertFalse($this->member($student)->library_access);
        $this->assertTrue($this->member($student)->live_access);
        $this->assertSame('active', $this->member($student)->status);
    }

    public function test_one_receipt_does_not_pay_twice_unless_the_reviewer_says_why(): void
    {
        $cohort = $this->cohort();
        $same = fn () => ['receipt' => UploadedFile::fake()->createWithContent('r.pdf', '%PDF-1.4 same')];
        $first = $this->sent($this->makeUser('student'), $cohort, 'full_bundle', $same());
        $sameImage = $this->sent($this->makeUser('student'), $cohort, 'full_bundle', $same() + ['tx_reference' => 'ab 12 34 56']);
        $sameReference = $this->sent($this->makeUser('student'), $cohort, 'full_bundle', ['tx_reference' => 'AB123456']);
        $this->approve($first);

        $this->assertStringContainsString($first->order_number, $this->refused(fn () => $this->approve($sameImage)));
        $this->assertSame(1, TeacherEarning::count());
        $this->approve($sameImage, 'أب دفع عن ولدين بتحويل واحد');
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'receipt.approved', 'reason' => 'أب دفع عن ولدين بتحويل واحد']);
        $this->refused(fn () => $this->approve($sameReference));
    }

    public function test_only_a_waiting_receipt_can_be_approved(): void
    {
        foreach (['failed', 'refunded'] as $status) {
            $order = $this->sent($this->makeUser('student'), $this->cohort());
            $order->update(['status' => $status]);
            $this->refused(fn () => $this->approve($order));
            $this->assertSame($status, $order->fresh()->status);
        }
        $this->assertSame(0, TeacherEarning::count());
    }

    public function test_the_server_counts_sessions_without_trusting_the_app(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort(['included_sessions_count' => 1]);
        $this->approve($this->sent($student, $cohort));
        [$one, $two] = [$this->liveClass($cohort), $this->liveClass($cohort)];
        $this->actingAs($student, 'sanctum');

        $this->postJson("/api/v1/sessions/{$one->session_id}/token")->assertOk();
        $this->postJson("/api/v1/sessions/{$one->session_id}/attendance/join")->assertOk();
        $this->postJson("/api/v1/sessions/{$one->session_id}/token")->assertOk();   // back after a network cut
        $this->postJson("/api/v1/sessions/{$two->session_id}/token")->assertForbidden()->assertJsonPath('requires_renewal', true);
        $this->assertSame(1, $this->member($student)->sessions_attended);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $student->id, 'type' => 'subscription_quota_reached']);
    }

    public function test_a_credit_pays_only_for_a_class_the_subscription_does_not_cover(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort(['included_sessions_count' => 1]);
        $this->approve($this->sent($student, $cohort));
        CreditLedger::create(['student_id' => $student->id, 'type' => 'credit_purchase', 'credits_amount' => 1, 'balance_after' => 1]);
        [$one, $two, $three] = [$this->liveClass($cohort), $this->liveClass($cohort), $this->liveClass($cohort)];
        $this->actingAs($student, 'sanctum');

        $this->postJson("/api/v1/sessions/{$one->session_id}/token")->assertOk();
        $this->assertSame(1, CreditLedger::getStudentBalance($student->id));
        $this->postJson("/api/v1/sessions/{$two->session_id}/token")->assertOk();
        $this->postJson("/api/v1/sessions/{$two->session_id}/token")->assertOk();
        $this->assertSame(0, CreditLedger::getStudentBalance($student->id));
        $this->postJson("/api/v1/sessions/{$three->session_id}/token")->assertForbidden();
    }

    public function test_the_class_chat_closes_with_the_subscription_but_not_in_the_middle_of_a_class(): void
    {
        $student = $this->makeUser('student');
        $cohort = $this->cohort();
        $this->approve($this->sent($student, $cohort));
        [$entered, $other] = [$this->liveClass($cohort), $this->liveClass($cohort)];
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/sessions/{$entered->session_id}/token")->assertOk();
        $this->member($student)->update(['ends_at' => now()->subMinute()]);

        $this->postJson("/api/v1/sessions/{$entered->session_id}/attendance/join")->assertOk();
        $this->postJson("/api/v1/sessions/{$other->session_id}/attendance/join")->assertForbidden();
    }

    public function test_an_ended_course_is_not_reopened_without_paying(): void
    {
        $student = $this->makeUser('student');
        $course = Course::create(['teacher_id' => $this->makeUser('teacher')->id, 'title' => 'دورة', 'price' => 5000, 'status' => Course::STATUS_PUBLISHED]);
        $order = Order::create(['user_id' => $student->id, 'course_id' => $course->id, 'amount' => 5000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'CCP']);
        $this->approve($order);
        $this->actingAs($student, 'sanctum');
        $this->postJson("/api/v1/courses/{$course->id}/progress", ['progress_percentage' => 40])->assertOk();

        $this->travel(31)->days();
        $this->artisan('pindo:expire-subscriptions');
        $this->postJson("/api/v1/courses/{$course->id}/progress", ['progress_percentage' => 50])->assertNotFound();
        $this->postJson("/api/v1/courses/{$course->id}/enroll")->assertStatus(402);
        $this->assertSame('cancelled', Enrollment::sole()->status);
    }

    public function test_a_name_cannot_become_a_spreadsheet_formula(): void
    {
        $cell = new \ReflectionMethod(ExportController::class, 'cell');
        $this->assertSame("'=HYPERLINK(\"http://x\")", $cell->invoke(null, '=HYPERLINK("http://x")'));
        $this->assertSame("'@SUM(A1)", $cell->invoke(null, '@SUM(A1)'));
        $this->assertSame('أمين', $cell->invoke(null, 'أمين'));
        $this->assertSame(-150.0, $cell->invoke(null, -150.0));
    }
}
