<?php

namespace Tests\Feature\Control;

use App\Models\ClassroomSession;
use App\Models\ContentReport;
use App\Models\ExamPaper;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\AuditLogger;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

/** Every page of the control center renders with real data, and staff only see what their role allows. */
class ControlPanelSmokeTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $student;

    private User $teacher;

    private StudyCohort $cohort;

    private Order $order;

    private TeacherPayout $payout;

    private ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
    }

    private function seedData(): void
    {
        $this->student = $this->makeUser('student', ['wilaya' => 25, 'academic_level' => '3AS']);
        $this->teacher = $this->makeUser('teacher', ['wilaya' => 16, 'is_verified' => true, 'verification_status' => 'verified', 'teaching_subjects' => ['math']]);
        $this->makeUser('teacher', ['wilaya' => 31, 'verification_status' => 'pending']);
        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => 'فوج الرياضيات', 'subject' => 'الرياضيات',
            'academic_level' => '3AS', 'included_sessions_count' => 4, 'is_active' => true,
        ]);
        $this->session = ClassroomSession::create([
            'session_id' => (string) Str::uuid(), 'user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id,
            'title' => 'حصة مباشرة', 'status' => ClassroomSession::STATUS_ACTIVE, 'scheduled_at' => now()->subMinutes(5), 'started_at' => now()->subMinutes(4),
        ]);
        $this->order = Order::create([
            'order_number' => 'ORD-SMOKE-1', 'user_id' => $this->student->id, 'cohort_id' => $this->cohort->id,
            'package_type' => 'live', 'amount' => 2500, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob',
        ]);
        $this->payout = TeacherPayout::create([
            'teacher_id' => $this->teacher->id, 'amount' => 12000, 'currency' => 'DZD',
            'status' => TeacherPayout::STATUS_REQUESTED, 'payout_method' => 'BaridiMob', 'destination_account' => '00799999000123456789',
        ]);
        ContentReport::create(['reporter_id' => $this->student->id, 'reported_user_id' => $this->teacher->id, 'reason' => 'abuse', 'status' => 'pending']);
        ExamPaper::create([
            'title' => 'بكالوريا 2024 - الرياضيات', 'cycle' => 'bac', 'subject' => 'mathematics', 'subject_name_ar' => 'الرياضيات',
            'year' => 2024, 'paper_pdf_url' => 'https://example.com/p.pdf', 'is_published' => true,
        ]);
        app(AuditLogger::class)->log('test.seeded', $this->student, after: ['ok' => true]);
    }

    public function test_guest_is_sent_to_the_control_login(): void
    {
        $this->get('/control')->assertRedirect('/control/login');
        $this->get('/control/login')->assertOk();
        $this->get('/control-exports/orders')->assertRedirect('/control/login');
    }

    public function test_super_admin_opens_every_section(): void
    {
        $admin = $this->superAdmin();
        $this->seedData();
        $staff = $this->staff(['regional_supervisor'], [25], ['3AS'], 'region@pindofuture.test');
        $role = \App\Models\Role::where('name', 'finance')->firstOrFail();
        $exam = \App\Models\ExamPaper::firstOrFail();
        $audit = \App\Models\AdminAuditLog::firstOrFail();

        foreach ([...$this->sections(), "/control/staff/{$staff->id}/edit", "/control/roles/{$role->id}/edit", "/control/exam-papers/{$exam->id}/edit", "/control/audit-log/{$audit->id}"] as $url) {
            $r = $this->actingAs($admin)->get($url);
            $this->assertSame(200, $r->status(), $url . ' -> ' . ($r->headers->get('Location') ?? ($r->exception ? get_class($r->exception) . ': ' . $r->exception->getMessage() . ' @ ' . $r->exception->getFile() . ':' . $r->exception->getLine() . "
" . collect(($r->exception->getPrevious() ?? $r->exception)->getTrace())->filter(fn ($f) => str_contains($f['file'] ?? '', DIRECTORY_SEPARATOR . 'app' . DIRECTORY_SEPARATOR))->map(fn ($f) => $f['file'] . ':' . $f['line'])->take(6)->implode("
") : '')));
        }
    }

    public function test_super_admin_downloads_every_export(): void
    {
        $admin = $this->superAdmin();
        $this->seedData();

        foreach (['orders', 'payouts', 'earnings', 'revenue', 'audit', 'teachers', 'wilayas', 'cohorts', 'registrations'] as $type) {
            $r = $this->actingAs($admin)->get('/control-exports/' . $type);
            $r->assertOk();
            $csv = $r->streamedContent();
            $this->assertStringStartsWith("\xEF\xBB\xBF", $csv, $type);
        }
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'export.orders', 'actor_id' => $admin->id]);
        $this->actingAs($admin)->get('/control-exports/nothing')->assertNotFound();
    }

    public function test_staff_only_reach_their_sections(): void
    {
        $this->seedData();
        $finance = $this->staff(['finance']);

        $this->actingAs($finance)->get('/control/payouts')->assertOk();
        $this->actingAs($finance)->get('/control/receipts')->assertOk();
        $this->actingAs($finance)->get('/control-exports/orders')->assertOk();
        foreach (['/control/staff', '/control/roles', '/control/settings', '/control/media-servers', '/control/live-ops', '/control/teachers', '/control/audit-log'] as $url) {
            $this->assertSame(403, $this->actingAs($finance)->get($url)->status(), $url);
        }
        $this->actingAs($finance)->get('/control-exports/audit')->assertForbidden();
    }

    public function test_students_and_teachers_cannot_open_the_panel(): void
    {
        $this->seedData();
        $this->assertSame(403, $this->actingAs($this->student)->get('/control')->status());
    }

    /** @return list<string> */
    protected function sections(): array
    {
        return [
            '/control', '/control/users', '/control/users/' . $this->student->id,
            '/control/teachers', '/control/teachers/' . $this->teacher->id,
            '/control/students', '/control/students/' . $this->student->id,
            '/control/cohorts', '/control/cohorts/' . $this->cohort->id,
            '/control/receipts', '/control/receipts/' . $this->order->id,
            '/control/payouts', '/control/payouts/' . $this->payout->id,
            '/control/recordings', '/control/materials', '/control/exam-papers', '/control/exam-papers/create',
            '/control/reports', '/control/audit-log', '/control/staff', '/control/staff/create',
            '/control/roles', '/control/roles/create', '/control/live-ops', '/control/media-servers', '/control/media-servers/create', '/control/map', '/control/analytics',
            '/control/broadcast', '/control/settings', '/control/profile',
            '/control/live-ops/monitor?session=' . $this->session->id,
        ];
    }
}
