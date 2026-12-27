<?php

namespace Tests\Feature;

use App\Filament\Resources\ContentReports\Pages\ListContentReports;
use App\Filament\Resources\ContentReports\Pages\ViewContentReport;
use App\Models\AdminAuditLog;
use App\Models\AppNotification;
use App\Models\ClassroomMessage;
use App\Models\ClassroomSession;
use App\Models\CohortChatMessage;
use App\Models\CohortMember;
use App\Models\ContentReport;
use App\Models\StudyCohort;
use App\Models\User;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Livewire\Livewire;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** A report opens a page with every tool; only "finish" closes it, and the reporter hears the result. */
class ContentReportHandlingTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $reporter;

    private User $rude;

    private StudyCohort $cohort;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->actingAs($this->superAdmin());
        Filament::setCurrentPanel(Filament::getPanel('control'));
        $this->reporter = $this->makeUser('student');
        $this->rude = $this->makeUser('student', ['name' => 'كريم']);
        $this->cohort = StudyCohort::create(['teacher_id' => $this->makeUser('teacher')->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'included_sessions_count' => 4, 'is_active' => true, 'monthly_price' => 2000]);
        foreach ([$this->reporter, $this->rude] as $student) {
            CohortMember::create(['cohort_id' => $this->cohort->id, 'student_id' => $student->id, 'status' => 'active', 'live_access' => true, 'library_access' => true, 'ends_at' => now()->addMonth()]);
        }
    }

    private function report(array $data, ?User $as = null)
    {
        return $this->actingAs($as ?? $this->reporter, 'sanctum')->postJson('/api/v1/compliance/report', $data + ['reason' => 'harassment']);
    }

    private function chatMessage(): CohortChatMessage
    {
        return CohortChatMessage::create(['cohort_id' => $this->cohort->id, 'sender_id' => $this->rude->id, 'sender_role' => 'student', 'text' => 'كلام سيء', 'message_type' => 'text']);
    }

    private function page(ContentReport $report)
    {
        $this->actingAs(User::where('role', 'admin')->sole(), 'web');

        return Livewire::test(ViewContentReport::class, ['record' => $report->id]);
    }

    public function test_the_person_and_the_text_come_from_the_message(): void
    {
        $message = $this->chatMessage();
        // Whoever the app names, the author of the message is the one reported
        $this->report(['cohort_chat_message_id' => $message->id, 'reported_user_id' => $this->cohort->teacher_id])->assertCreated();
        $report = ContentReport::sole();
        $this->assertSame([$this->rude->id, 'كلام سيء'], [$report->reported_user_id, $report->reported_text]);

        $this->report(['cohort_chat_message_id' => $message->id])->assertCreated();
        $this->assertSame(1, ContentReport::count());
        $this->report(['cohort_chat_message_id' => $message->id], $this->makeUser('student'))->assertForbidden();
        $this->report(['cohort_chat_message_id' => $message->id], $this->rude)->assertStatus(422);
        $this->report(['cohort_chat_message_id' => 999])->assertStatus(422)->assertJsonPath('message', 'الرسالة لم تعد موجودة.');
    }

    public function test_a_classroom_message_is_reported_with_its_session(): void
    {
        $session = ClassroomSession::create(['user_id' => $this->cohort->teacher_id, 'cohort_id' => $this->cohort->id, 'title' => 'درس', 'status' => 'active']);
        $message = ClassroomMessage::create(['session_id' => $session->session_id, 'user_id' => $this->rude->id, 'message' => 'سب']);
        $this->report(['classroom_message_id' => $message->id])->assertCreated();
        $this->assertSame([$session->id, 'سب'], [ContentReport::sole()->classroom_session_id, ContentReport::sole()->reported_text]);
        $this->report(['classroom_message_id' => $message->id], $this->makeUser('student'))->assertForbidden();

        $message->delete();
        $this->assertSame('سب', ContentReport::sole()->reported_text);
    }

    public function test_every_tool_works_without_closing_the_report(): void
    {
        $message = $this->chatMessage();
        $this->report(['cohort_chat_message_id' => $message->id]);
        $report = ContentReport::sole();

        $this->page($report)->assertSee('كلام سيء')->assertSee('كريم')
            ->callAction('warnPerson', ['text' => 'احترم زملاءك في المحادثة'])->assertHasNoActionErrors();
        $this->page($report)->callAction('deleteMessage', ['reason' => 'سب صريح'])->assertHasNoActionErrors();
        $this->page($report)->callAction('messageReporter', ['message' => 'هل تكرر هذا؟'])->assertHasNoActionErrors();

        $this->assertNull($message->fresh());
        $this->assertSame(['in_progress', 'كلام سيء'], [$report->fresh()->status, $report->fresh()->reported_text]);
        $warning = AppNotification::where('type', 'moderation_warning')->sole();
        $this->assertSame($this->rude->id, $warning->user_id);
        $this->assertStringNotContainsString($this->reporter->name, $warning->body);
        $this->assertSame(['report.person_warned', 'report.message_deleted', 'report.reporter_messaged'], AdminAuditLog::where('subject_type', 'ContentReport')->orderBy('id')->pluck('action')->all());
        Livewire::test(ListContentReports::class)->assertCanSeeTableRecords([$report])->assertSee('قيد المعالجة');
    }

    public function test_the_reporter_answers_and_hears_the_result(): void
    {
        $this->report(['reason' => 'spam']);
        $report = ContentReport::sole();
        $this->page($report)->assertActionHidden('warnPerson')->assertActionHidden('deleteMessage')
            ->callAction('messageReporter', ['message' => 'من أزعجك؟']);

        $this->actingAs($this->reporter, 'sanctum');
        $this->getJson('/api/v1/support/cases')->assertJsonPath('data.0.type', 'reports')->assertJsonPath('data.0.waiting_for_you', true);
        $this->postJson("/api/v1/support/reports/{$report->id}/messages", ['message' => 'كريم'])->assertCreated();
        $this->actingAs($this->rude, 'sanctum')->getJson("/api/v1/support/reports/{$report->id}")->assertForbidden();

        $this->page($report)->callAction('setPerson', ['user_id' => $this->rude->id])->assertHasNoActionErrors();
        $this->page($report)->callAction('finish', ['founded' => 'yes', 'message' => 'أنذرنا صاحب الإزعاج.', 'note' => 'سري: أول مرة'])->assertHasNoActionErrors();
        $this->assertSame(['resolved', $this->rude->id], [$report->fresh()->status, $report->fresh()->reported_user_id]);
        $this->assertSame('أنذرنا صاحب الإزعاج.', AppNotification::where('user_id', $this->reporter->id)->latest('id')->first()->body);

        $shown = $this->actingAs($this->reporter, 'sanctum')->getJson("/api/v1/support/reports/{$report->id}")->assertOk()->assertJsonPath('data.is_open', false);
        $this->assertStringNotContainsString('سري', $shown->getContent());
        $this->page($report)->assertActionHidden('finish')->callAction('reopen', ['reason' => 'تكرر الإزعاج']);
        $this->assertSame('in_progress', $report->fresh()->status);
    }

    public function test_the_pages_open_and_other_staff_are_kept_out(): void
    {
        $this->report(['reason' => 'spam']);
        $url = '/control/reports/' . ContentReport::sole()->id;
        $this->actingAs(User::where('role', 'admin')->sole(), 'web')->get($url)->assertOk()->assertSee('الأدوات');
        $this->flushSession()->actingAs($this->staff(['finance']), 'web')->get($url)->assertForbidden();
    }
}
