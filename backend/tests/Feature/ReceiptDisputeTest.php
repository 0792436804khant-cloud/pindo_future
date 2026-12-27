<?php

namespace Tests\Feature;

use App\Filament\Resources\SupportCases\Pages\ListSupportCases;
use App\Filament\Resources\SupportCases\Pages\ViewSupportCase;
use App\Models\AppNotification;
use App\Models\CaseMessage;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\SupportCase;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\AccountDeletionService;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\ReceiptReviewService;
use App\Services\MediaCleanupService;
use App\Services\Support\SupportCaseService;
use App\Services\TeacherPayoutService;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Livewire\Livewire;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** Complaints about receipts, lost time given back, held earnings, refunds, and support questions. */
class ReceiptDisputeTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $root;

    private User $teacher;

    private User $student;

    private StudyCohort $cohort;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        Storage::fake('public');
        $this->root = $this->superAdmin();
        $this->teacher = $this->makeUser('teacher');
        $this->student = $this->makeUser('student');
        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'included_sessions_count' => 8, 'max_students' => 50, 'sells_live' => true, 'live_sessions_price' => 2000,
        ])->refresh();
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    private function receipt(array $extra = []): Order
    {
        return Order::findOrFail($this->actingAs($this->student, 'sanctum')->post("/api/v1/student/cohorts/{$this->cohort->id}/subscribe-receipt", $extra + [
            'receipt' => UploadedFile::fake()->createWithContent('r.pdf', '%PDF-1.4 ' . uniqid('', true)), 'payment_method' => 'BaridiMob',
        ], ['Accept' => 'application/json'])->assertCreated()->json('data.order_id'));
    }

    private function approved(array $extra = []): Order
    {
        $order = $this->receipt($extra);
        app(ReceiptReviewService::class)->approve($order, $this->root, received: 2000.0);

        return $order->fresh();
    }

    private function complain(Order $order, string $reason, array $extra = [], ?User $as = null)
    {
        return $this->actingAs($as ?? $this->student, 'sanctum')->post("/api/v1/support/orders/{$order->id}/complaint", $extra + [
            'reason' => $reason, 'message' => 'دفعت ولم يُفتح لي شيء',
        ], ['Accept' => 'application/json']);
    }

    private function openCase(Order $order, string $reason = 'refund'): SupportCase
    {
        return SupportCase::findOrFail($this->complain($order, $reason)->assertCreated()->json('data.id'));
    }

    private function cases(): SupportCaseService
    {
        return app(SupportCaseService::class);
    }

    private function member(): CohortMember
    {
        return CohortMember::where('student_id', $this->student->id)->sole();
    }

    private function refused(callable $do): string
    {
        try {
            $do();
        } catch (AdminActionException $e) {
            return $e->getMessage();
        }
        $this->fail('It should have been refused.');
    }

    public function test_a_waiting_receipt_can_be_disputed_only_once_it_is_late(): void
    {
        $order = $this->receipt();
        $this->complain($order, 'late_review')->assertStatus(422)->assertJsonPath('status', 'error');
        $this->getJson('/api/v1/student/orders')->assertJsonPath('data.0.complaint_reasons', []);

        $this->travel(25)->hours();
        $this->getJson('/api/v1/student/orders')->assertJsonPath('data.0.complaint_reasons.0.key', 'late_review');
        $this->complain($order, 'not_activated')->assertStatus(422);
        $this->complain($order, 'late_review')->assertCreated();
        $this->complain($order, 'late_review')->assertStatus(422);
        $this->getJson('/api/v1/student/orders')->assertJsonPath('data.0.case.is_open', true)->assertJsonPath('data.0.complaint_reasons', []);
        $this->assertSame(1, AppNotification::where('user_id', $this->root->id)->where('type', 'support_case_staff')->count());
    }

    public function test_nobody_else_reaches_the_complaint(): void
    {
        $case = $this->openCase($this->approved());
        $other = $this->makeUser('student');
        $this->complain($case->order, 'refund', as: $other)->assertNotFound();
        $this->actingAs($other, 'sanctum');
        $this->getJson("/api/v1/support/cases/{$case->id}")->assertForbidden();
        $this->postJson("/api/v1/support/cases/{$case->id}/messages", ['message' => 'x'])->assertForbidden();
        $this->postJson("/api/v1/support/cases/{$case->id}/withdraw")->assertForbidden();
        $this->actingAs($this->teacher, 'sanctum')->getJson("/api/v1/support/cases/{$case->id}")->assertForbidden();
    }

    public function test_the_lost_time_is_added_when_a_late_receipt_is_approved(): void
    {
        $order = $this->receipt();
        // Promised in 24 hours, answered on the third day: two days lost
        $this->travel(71)->hours();
        app(ReceiptReviewService::class)->approve($order, $this->root, received: 2000.0);

        $this->assertSame(2, $order->fresh()->credited_days);
        $this->assertEqualsWithDelta(32, now()->diffInDays($this->member()->ends_at), 0.01);
        $this->assertEqualsWithDelta(32, now()->diffInDays($order->fresh()->subscription_ends_at), 0.01);
        $this->assertStringContainsString('عن تأخرنا', AppNotification::where('type', 'subscription_approved')->sole()->body);
    }

    public function test_an_answer_in_time_adds_nothing_and_a_very_late_one_is_capped(): void
    {
        $this->assertSame(0, $this->approved()->credited_days);
        $this->student = $this->makeUser('student');
        $late = $this->receipt();
        $this->travel(90)->days();
        app(ReceiptReviewService::class)->approve($late, $this->root, received: 2000.0);
        $this->assertSame(30, $late->fresh()->credited_days);
    }

    public function test_a_wrong_rejection_is_repaired_from_the_complaint_with_its_lost_time(): void
    {
        $order = $this->receipt();
        app(ReceiptReviewService::class)->reject($order, 'الوصل غير واضح.', $this->root);
        $this->refused(fn () => app(ReceiptReviewService::class)->approve($order, $this->root));

        $case = $this->openCase($order->fresh(), 'rejected_wrongly');
        $this->travel(30)->hours();
        $this->actingAs($this->root, 'web');
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])->assertSee('الفوج 1 من 1')
            ->callAction('approve', ['received' => 1500, 'arrived' => true])->assertHasActionErrors(['received']);
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])
            ->callAction('approve', ['received' => 2000, 'arrived' => true])->assertHasNoActionErrors();

        $this->assertSame(['completed', 2], [$order->fresh()->status, $order->fresh()->credited_days]);
        $this->assertSame(['closed', 'approved'], [$case->fresh()->status, $case->fresh()->decision]);
        $this->assertSame('active', $this->member()->status);
        $this->assertSame('available', TeacherEarning::sole()->status);
    }

    public function test_the_teachers_money_waits_while_the_complaint_is_open(): void
    {
        $other = $this->approved();
        $this->student = $this->makeUser('student');
        $order = $this->approved();
        $case = $this->openCase($order);
        $this->assertSame(['available', 'held'], TeacherEarning::orderBy('id')->pluck('status')->all());
        $this->assertSame(1, AppNotification::where('user_id', $this->teacher->id)->where('type', 'earning_held')->count());
        $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/teacher/earnings')
            ->assertJsonPath('summary.available_balance', 1700)->assertJsonPath('summary.held_balance', 1700)->assertJsonPath('summary.total_sales_count', 2);

        $this->actingAs($this->student, 'sanctum')->postJson("/api/v1/support/cases/{$case->id}/withdraw")
            ->assertOk()->assertJsonPath('data.is_open', false)->assertJsonPath('data.status_label', 'أغلقها صاحبها');
        $this->assertSame(['available', 'available'], TeacherEarning::orderBy('id')->pluck('status')->all());
        $this->assertNotNull($other);
    }

    public function test_a_withdrawal_with_disputed_money_is_not_paid(): void
    {
        $order = $this->approved();
        TeacherEarning::query()->update(['net_amount' => 5000]);
        $this->teacher->update(['is_verified' => true]);
        $payout = TeacherPayout::create(['teacher_id' => $this->teacher->id, 'amount' => 5000, 'currency' => 'DZD', 'status' => TeacherPayout::STATUS_REQUESTED,
            'payout_method' => 'ccp', 'destination_account' => '12345678', 'payout_reference' => 'P1', 'requested_at' => now()]);
        TeacherEarning::query()->update(['payout_id' => $payout->id, 'status' => 'pending']);
        $case = $this->openCase($order);
        $this->assertSame('pending', TeacherEarning::sole()->status);

        $this->assertStringContainsString($order->order_number, $this->refused(fn () => app(PayoutReviewService::class)->approve($payout, $this->root)));
        app(PayoutReviewService::class)->reject($payout->fresh(), 'في الطلب شكوى مفتوحة', $this->root);
        $this->assertSame('held', TeacherEarning::sole()->status);
        $this->cases()->finish($case, $this->root, false, 'الاشتراك مفتوح منذ البداية');
        $this->assertSame('available', TeacherEarning::sole()->status);
    }

    public function test_a_refund_closes_the_access_and_is_taken_from_the_balance(): void
    {
        $order = $this->approved(['paid_amount' => 2000]);
        $case = $this->openCase($order);
        $this->assertStringContainsString('بين 1 و2000', $this->refused(fn () => $this->cases()->refund($case, $this->root, 2500, 'T1', true, 'طلب التلميذ')));
        $this->actingAs($this->root, 'web');
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])
            ->callAction('refund', ['amount' => 2000, 'reference' => 'TRX99', 'close_access' => true, 'reason' => 'لم يستفد من الحصص'])->assertHasNoActionErrors();

        $this->assertSame(['refunded', '2000.00'], [$order->fresh()->status, $order->fresh()->refunded_amount]);
        $this->assertSame(['cancelled', false], [$this->member()->status, $this->member()->live_access]);
        $this->assertSame(0, $this->cohort->fresh()->enrolled_count);
        $this->assertSame([0.0, 0.0], [(float) TeacherEarning::sum('net_amount'), (float) TeacherEarning::sum('platform_fee')]);
        $this->assertSame(2, TeacherEarning::where('status', 'available')->count());
        $this->assertStringContainsString('TRX99', AppNotification::where('user_id', $this->student->id)->where('type', 'support_case')->sole()->body);
        $this->refused(fn () => $this->cases()->reopen($case->fresh(), $this->root, 'محاولة أخرى'));
    }

    public function test_a_partial_refund_keeps_the_subscription_and_overpaid_money_costs_the_teacher_nothing(): void
    {
        $order = $this->receipt(['paid_amount' => 2300]);
        app(ReceiptReviewService::class)->approve($order, $this->root, received: 2300.0);
        $case = $this->openCase($order->fresh(), 'receipt_other');
        $this->cases()->refund($case, $this->root, 300, 'T1', false, 'أرسل أكثر من السعر');
        $this->assertSame(['completed', 'active'], [$order->fresh()->status, $this->member()->status]);
        $this->assertSame(1700.0, (float) TeacherEarning::sum('net_amount'));

        // Half of the price: half of the earning
        $second = $this->openCase($order->fresh());
        $this->cases()->refund($second, $this->root, 1000, 'T2', false, 'نصف الحصص لم تُقدّم');
        $this->assertSame(850.0, (float) TeacherEarning::sum('net_amount'));
        $this->assertSame(1000.0, $this->cases()->refundable($order->fresh()));
    }

    public function test_a_refund_leaves_what_another_receipt_paid_for(): void
    {
        $this->approved();
        $this->travel(5)->days();
        $renewal = $this->approved();
        $this->assertSame(16, $this->member()->sessions_quota);
        $this->cases()->refund($this->openCase($renewal), $this->root, 2000, 'T1', true, 'جدد بالخطأ');

        $this->assertSame(['active', 8, true], [$this->member()->status, $this->member()->sessions_quota, $this->member()->live_access]);
        $this->assertEqualsWithDelta(25, now()->diffInDays($this->member()->ends_at), 0.01);
    }

    public function test_money_of_a_receipt_never_approved_is_returned_without_touching_the_teacher(): void
    {
        $order = $this->receipt(['paid_amount' => 1500]);
        app(ReceiptReviewService::class)->reject($order, 'المبلغ ناقص 500 دج', $this->root);
        $this->cases()->refund($this->openCase($order->fresh()), $this->root, 1500, 'T1', false, 'أعدنا له ما دفع');
        $this->assertSame('refunded', $order->fresh()->status);
        $this->assertSame(0, TeacherEarning::count());
        $this->assertSame('cancelled', $this->member()->status);
    }

    public function test_compensation_extends_an_ended_subscription(): void
    {
        $order = $this->approved();
        $this->travel(35)->days();
        $case = $this->openCase($order, 'receipt_other');
        $this->actingAs($this->root, 'web');
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])
            ->callAction('compensate', ['days' => 0, 'sessions' => 0, 'reason' => 'لا شيء'])->assertNotified('حدد أياماً (حتى 60) أو حصصاً (حتى 30) تُضاف للتلميذ.');
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])
            ->callAction('compensate', ['days' => 7, 'sessions' => 2, 'reason' => 'انقطعت حصتان'])->assertHasNoActionErrors();
        $this->assertSame([10, 'active'], [$this->member()->sessions_quota, $this->member()->status]);
        $this->assertEqualsWithDelta(7, now()->diffInDays($this->member()->ends_at), 0.01);
        $this->assertSame(['compensated', 7, 2], [$case->fresh()->decision, $case->fresh()->added_days, $case->fresh()->added_sessions]);
        $this->refused(fn () => $this->cases()->compensate($case->fresh(), $this->root, 7, 0, 'مرة ثانية'));
    }

    public function test_the_conversation_and_its_pictures_stay_private(): void
    {
        $id = $this->complain($this->approved(), 'not_activated', ['image' => UploadedFile::fake()->image('p.jpg')])->assertCreated()->json('data.id');
        $case = SupportCase::findOrFail($id);
        $path = CaseMessage::sole()->image_path;
        $this->assertStringStartsWith('receipts/cases/', $path);
        $this->get(CaseMessage::sole()->imageUrl())->assertOk();
        $this->get('/api/v1/media/case-images/' . CaseMessage::sole()->id)->assertForbidden();
        $this->assertNotContains($path, app(MediaCleanupService::class)->leftOverFiles());

        $this->actingAs($this->root, 'web');
        Livewire::test(ListSupportCases::class)->assertCanSeeTableRecords([$case])->assertSee('ينتظر ردك');
        Livewire::test(ViewSupportCase::class, ['record' => $id])->callAction('answer', ['message' => 'أي حصة لم تُفتح؟'])->assertHasNoActionErrors();
        $this->assertSame('user', $case->fresh()->waiting_on);
        $this->get("/control/cases/{$id}")->assertOk()->assertSee('أي حصة لم تُفتح؟');

        $this->actingAs($this->student, 'sanctum');
        $this->getJson('/api/v1/support/cases')->assertJsonPath('data.0.waiting_for_you', true)->assertJsonPath('data.0.last_message', 'أي حصة لم تُفتح؟');
        $this->postJson("/api/v1/support/cases/{$id}/messages", [])->assertStatus(422)->assertJsonPath('message', 'اكتب رسالة أو أرفق صورة.');
        $this->postJson("/api/v1/support/cases/{$id}/messages", ['message' => 'حصة الأحد'])->assertCreated()
            ->assertJsonPath('data.messages.1.from_staff', true)->assertJsonPath('data.messages.2.body', 'حصة الأحد')
            ->assertJsonMissingPath('data.messages.1.sender_id');
        $this->assertSame('staff', $case->fresh()->waiting_on);

        $this->cases()->finish($case, $this->root, true, 'فُتحت الحصة الآن');
        $this->postJson("/api/v1/support/cases/{$id}/messages", ['message' => 'شكراً'])->assertStatus(422);
    }

    public function test_a_support_question_reaches_the_control_center(): void
    {
        $ask = fn (array $data) => $this->actingAs($this->teacher, 'sanctum')->postJson('/api/v1/support/cases', $data);
        $ask(['category' => 'nope', 'message' => 'السلام عليكم'])->assertStatus(422)->assertJsonPath('message', 'اختر نوع المشكلة.');
        $ask(['category' => 'payout', 'message' => 'متى يصل السحب؟'])->assertCreated()->assertJsonPath('data.title', 'المستحقات والسحب');
        $case = SupportCase::sole();
        $this->refused(fn () => $this->cases()->approveReceipt($case, $this->root));
        foreach (range(1, 4) as $i) {
            $ask(['category' => 'other', 'message' => "سؤال رقم {$i}"])->assertCreated();
        }
        $ask(['category' => 'other', 'message' => 'سؤال سادس'])->assertStatus(422);
        $this->actingAs($this->root, 'web')->get("/control/cases/{$case->id}")->assertOk()->assertSee('متى يصل السحب؟');
    }

    public function test_staff_who_only_see_receipts_cannot_decide(): void
    {
        $case = $this->openCase($this->approved());
        $this->actingAs($this->staff(['support']), 'web');
        Livewire::test(ViewSupportCase::class, ['record' => $case->id])
            ->assertActionHidden('answer')->assertActionHidden('finish')->assertActionHidden('refund')->assertActionHidden('compensate');
        $this->flushSession()->actingAs($this->staff(['content_moderator'], email: 'm@pindofuture.test'), 'web')->get('/control/cases')->assertForbidden();
    }

    public function test_old_receipts_can_no_longer_be_disputed(): void
    {
        $order = $this->approved();
        $this->travel(61)->days();
        $this->complain($order, 'refund')->assertStatus(422);
    }
}
