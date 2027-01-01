<?php

namespace Tests\Feature\Control;

use App\Filament\Pages\BroadcastNotifications;
use App\Filament\Pages\PlatformSettingsPage;
use App\Filament\Resources\ContentReports\Pages\ListContentReports;
use App\Filament\Resources\ContentReports\Pages\ViewContentReport;
use App\Filament\Resources\ExamPapers\Pages\CreateExamPaper;
use App\Filament\Resources\Payouts\Pages\ListPayouts;
use App\Filament\Resources\Receipts\Pages\ViewReceipt;
use App\Filament\Resources\Roles\Pages\CreateRole;
use App\Filament\Resources\Staff\Pages\CreateStaff;
use App\Filament\Resources\Teachers\Pages\ListTeachers;
use App\Filament\Resources\Teachers\Pages\ViewTeacher;
use App\Filament\Resources\Users\Pages\ViewUser;
use App\Models\AppNotification;
use App\Models\ContentReport;
use App\Models\ExamPaper;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\PlatformSettings;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\TestCase;

/** The buttons of the panel do what they say, through the same services as the API. */
class ControlPanelActionsTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->admin = $this->superAdmin();
        $this->actingAs($this->admin);
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    public function test_teacher_is_approved_from_the_list_and_rejected_with_a_reason(): void
    {
        $a = $this->makeUser('teacher', ['verification_status' => 'pending']);
        $b = $this->makeUser('teacher', ['verification_status' => 'pending']);

        Livewire::test(ListTeachers::class)
            ->assertCanSeeTableRecords([$a, $b])
            ->callAction(TestAction::make('approveTeacher')->table($a));
        $this->assertSame('verified', $a->fresh()->verification_status);

        Livewire::test(ViewTeacher::class, ['record' => $b->getRouteKey()])
            ->callAction('rejectTeacher', ['reason' => ''])
            ->assertHasActionErrors(['reason' => 'required']);
        $this->assertSame('pending', $b->fresh()->verification_status);

        Livewire::test(ViewTeacher::class, ['record' => $b->getRouteKey()])
            ->callAction('rejectTeacher', ['reason' => 'الوثيقة غير واضحة أو مقطوعة.'])
            ->assertHasNoActionErrors();
        $this->assertSame('rejected', $b->fresh()->verification_status);
    }

    public function test_teacher_visit_and_commune_are_recorded(): void
    {
        $teacher = $this->makeUser('teacher', ['wilaya' => 25]);
        $this->seed(\Database\Seeders\CommuneSeeder::class);
        $commune = \App\Models\Commune::where('wilaya_code', 25)->firstOrFail();

        Livewire::test(ViewTeacher::class, ['record' => $teacher->getRouteKey()])
            ->callAction('recordVisit', ['visited_on' => now()->toDateString(), 'purpose' => 'contract', 'outcome' => 'تم توقيع العقد'])
            ->assertHasNoActionErrors()
            ->callAction('setCommune', ['wilaya' => 25, 'commune_id' => $commune->id])
            ->assertHasNoActionErrors();

        $this->assertDatabaseHas('teacher_visits', ['teacher_id' => $teacher->id, 'purpose' => 'contract']);
        $this->assertSame($commune->id, $teacher->fresh()->commune_id);
    }

    public function test_receipt_is_approved_from_its_page(): void
    {
        $teacher = $this->makeUser('teacher', ['is_verified' => true]);
        $student = $this->makeUser('student');
        $cohort = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'فوج', 'subject' => 'الرياضيات', 'academic_level' => '3AS', 'included_sessions_count' => 4, 'is_active' => true, 'monthly_price' => 2000]);
        $order = Order::create(['order_number' => 'ORD-UI', 'user_id' => $student->id, 'cohort_id' => $cohort->id, 'package_type' => 'live', 'amount' => 2000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob']);

        Livewire::test(ViewReceipt::class, ['record' => $order->id])->callAction('approveReceipt', ['received' => 2000, 'arrived' => true])->assertHasNoActionErrors();

        $this->assertSame(Order::STATUS_COMPLETED, $order->fresh()->status);
    }

    public function test_payout_is_approved_from_the_table(): void
    {
        $payout = TeacherPayout::create(['teacher_id' => $this->makeUser('teacher')->id, 'amount' => 5000, 'currency' => 'DZD', 'status' => TeacherPayout::STATUS_REQUESTED, 'payout_method' => 'BaridiMob', 'destination_account' => '00799999000123456789']);

        Livewire::test(ListPayouts::class)->callAction(TestAction::make('approvePayout')->table($payout), ['notes' => 'TX-1']);

        $this->assertSame(TeacherPayout::STATUS_COMPLETED, $payout->fresh()->status);
    }

    public function test_user_actions_suspend_note_and_reset_password(): void
    {
        $student = $this->makeUser('student');

        Livewire::test(ViewUser::class, ['record' => $student->getRouteKey()])
            ->callAction('addNote', ['body' => 'اتصل بخصوص مشكلة الدفع'])
            ->assertHasNoActionErrors()
            ->callAction('suspend', ['reason' => 'مخالفة قواعد الحصة'])
            ->assertHasNoActionErrors()
            ->callAction('resetPassword', ['reason' => 'طلب الولي إعادة التعيين'])
            ->assertHasNoActionErrors();

        $this->assertTrue($student->fresh()->isSuspended());
        $this->assertDatabaseHas('admin_user_notes', ['user_id' => $student->id]);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'user.password_reset', 'subject_id' => $student->id]);
    }

    public function test_report_is_resolved_and_message_author_suspended(): void
    {
        $reported = $this->makeUser('student');
        $report = ContentReport::create(['reporter_id' => $this->makeUser('student')->id, 'reported_user_id' => $reported->id, 'reason' => 'abuse', 'status' => 'pending']);

        Livewire::test(ListContentReports::class)->assertSee('معالجة');
        Livewire::test(ViewContentReport::class, ['record' => $report->id])
            ->callAction('suspendPerson', ['reason' => 'ألفاظ مسيئة في الدردشة'])->assertHasNoActionErrors();
        // Handling it does not close it
        $this->assertTrue($reported->fresh()->isSuspended());
        $this->assertSame('in_progress', $report->fresh()->status);

        Livewire::test(ViewContentReport::class, ['record' => $report->id])
            ->callAction('finish', ['founded' => 'yes', 'message' => 'راجعنا بلاغك واتخذنا الإجراء.', 'note' => 'جُمّد الحساب'])->assertHasNoActionErrors();
        $this->assertSame('resolved', $report->fresh()->status);
    }

    public function test_staff_account_and_role_are_created_from_the_forms(): void
    {
        Livewire::test(CreateStaff::class)
            ->fillForm([
                'name' => 'موظف المالية', 'email' => 'finance.new@pindofuture.test',
                'staff_roles' => [Role::where('name', 'finance')->value('id')],
            ])
            ->call('create')
            ->assertHasNoFormErrors();
        $staff = User::where('email', 'finance.new@pindofuture.test')->firstOrFail();
        $this->assertTrue($staff->isStaff());
        $this->assertTrue($staff->hasAdminPermission('payouts.approve'));

        Livewire::test(CreateRole::class)
            ->fillForm(['label' => 'مراقبة ليلية', 'name' => 'night_watch'])
            ->call('create')
            ->assertHasNoFormErrors();
        $this->assertTrue(Role::where('name', 'night_watch')->where('is_staff', true)->exists());
    }

    public function test_exam_paper_is_created(): void
    {
        Livewire::test(CreateExamPaper::class)
            ->fillForm([
                'title' => 'بكالوريا 2025 - الفيزياء', 'cycle' => 'bac', 'subject' => 'physics', 'subject_name_ar' => 'الفيزياء',
                'year' => 2025, 'session_type' => 'main', 'paper_pdf_url' => 'https://example.com/bac.pdf',
            ])
            ->call('create')
            ->assertHasNoFormErrors();

        $this->assertNotEmpty(ExamPaper::firstOrFail()->exam_code);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'exam.created']);
    }

    public function test_settings_page_saves_rates_as_fractions(): void
    {
        Livewire::test(PlatformSettingsPage::class)
            ->set('data.commission__live_rate', 12.5)
            ->call('save')
            ->assertHasNoErrors();

        $this->assertSame(0.125, app(PlatformSettings::class)->float('commission.live_rate'));
    }

    public function test_settings_page_switches_live_quality_measurement(): void
    {
        $this->assertSame(0, app(PlatformSettings::class)->int('live.quality_telemetry'));

        foreach ([true => 1, false => 0] as $state => $stored) {
            Livewire::test(PlatformSettingsPage::class)
                ->set('data.live__quality_telemetry', (bool) $state)
                ->call('save')
                ->assertHasNoErrors();
            $this->assertSame($stored, app(PlatformSettings::class)->int('live.quality_telemetry'));
        }
    }

    public function test_broadcast_page_explains_an_empty_audience(): void
    {
        $this->makeUser('student', ['wilaya' => null]);
        Livewire::test(BroadcastNotifications::class)
            ->set('data.wilayas', [25])
            ->assertSee('عدد المستلمين: 0')
            ->assertSee('لم يكتبوا ولايتهم')
            ->assertActionDisabled('send')
            ->set('data.wilayas', [])
            ->assertSee('عدد المستلمين: 1')
            ->assertDontSee('لم يكتبوا ولايتهم')
            ->assertActionEnabled('send');
    }

    public function test_broadcast_page_sends_to_students(): void
    {
        $this->makeUser('student', ['wilaya' => 25]);
        $this->makeUser('teacher', ['wilaya' => 25]);

        Livewire::test(BroadcastNotifications::class)
            ->set('data.roles', ['student'])
            ->set('data.title', 'إعلان')
            ->set('data.body', 'تبدأ المراجعات يوم السبت')
            ->call('send')
            ->assertHasNoErrors();

        $this->assertSame(1, AppNotification::where('type', 'admin_announcement')->count());
    }
}
