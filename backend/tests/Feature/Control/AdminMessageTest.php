<?php

namespace Tests\Feature\Control;

use App\Filament\Resources\SupportCases\Pages\ListSupportCases;
use App\Filament\Resources\Teachers\Pages\ListTeachers;
use App\Filament\Resources\Teachers\Pages\ViewTeacher;
use App\Models\AppNotification;
use App\Models\SupportCase;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Support\SupportCaseService;
use App\Services\Teachers\TeacherVerificationService;
use Filament\Actions\Testing\TestAction;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Livewire\Livewire;
use Tests\TestCase;

/** The administration writes to anyone who uses the app, and they can answer. */
class AdminMessageTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        $this->seedAccess();
        $this->admin = $this->superAdmin();
        $this->actingAs($this->admin);
        Filament::setCurrentPanel(Filament::getPanel('control'));
    }

    public function test_a_message_from_the_teachers_page_opens_a_conversation_they_can_answer(): void
    {
        $teacher = $this->makeUser('teacher', ['verification_status' => 'pending']);
        Livewire::test(ListTeachers::class)->callAction(TestAction::make('sendMessage')->table($teacher), ['message' => ''])
            ->assertHasFormErrors(['message']);
        Livewire::test(ViewTeacher::class, ['record' => $teacher->getRouteKey()])
            ->callAction('sendMessage', ['message' => 'أكمل توثيق حسابك من فضلك.'])->assertHasNoActionErrors();

        $case = SupportCase::sole();
        $this->assertSame($case->id, AppNotification::where('user_id', $teacher->id)->where('type', 'support_case')->sole()->data['case_id']);
        $this->actingAs($teacher, 'sanctum')->getJson('/api/v1/support/cases')->assertOk()
            ->assertJsonPath('data.0.title', 'رسالة من الإدارة')->assertJsonPath('data.0.status_label', 'يمكنك الرد')
            ->assertJsonPath('data.0.last_message', 'أكمل توثيق حسابك من فضلك.');
        $this->postJson("/api/v1/support/cases/{$case->id}/messages", ['message' => 'حسناً، سأفعل.'])->assertCreated()
            ->assertJsonPath('data.can_withdraw', false);
        $this->assertSame(1, SupportCase::waitingForStaff()->count());

        // The next message continues the same conversation.
        app(SupportCaseService::class)->message($teacher, $this->admin, 'شكراً لك.');
        $this->assertSame(3, SupportCase::sole()->messages()->count());
    }

    public function test_one_message_goes_to_several_people_each_in_their_own_conversation(): void
    {
        $student = $this->makeUser('student', ['name' => 'أمين']);
        $parent = $this->makeUser('parent');
        Livewire::test(ListSupportCases::class)
            ->callAction('newMessage', ['people' => [$student->id, $parent->id], 'message' => 'مرحباً بكم'])->assertHasNoActionErrors();
        $this->assertEqualsCanonicalizing([$student->id, $parent->id], SupportCase::pluck('user_id')->all());
    }

    public function test_permission_scope_and_suspended_accounts_are_respected(): void
    {
        $student = $this->makeUser('student', ['wilaya' => 25]);
        $service = app(SupportCaseService::class);
        $refused = function (User $actor, User $to) use ($service) {
            try {
                $service->message($to, $actor, 'مرحباً');
            } catch (AdminActionException) {
                return true;
            }

            return false;
        };
        $this->assertTrue($refused($this->staff(['finance'], email: 'finance@pindofuture.test'), $student));
        $manager = $this->staff(['operations_manager'], [16], email: 'far@pindofuture.test');
        $this->assertTrue($manager->hasAdminPermission('notifications.send'));
        $this->assertTrue($refused($manager, $student));
        $this->assertTrue($refused($this->admin, tap($student)->forceFill(['suspended_at' => now()])));
        $this->assertSame(0, SupportCase::count());
    }

    public function test_the_teacher_card_shows_what_was_sent_for_verification(): void
    {
        $teacher = $this->makeUser('teacher', ['phone' => '0550123456', 'verification_status' => 'unverified']);
        $verification = app(TeacherVerificationService::class);
        $verification->saveDetails($teacher, ['kind' => 'other', 'kind_details' => 'مبرمج وأعطي دروساً']);
        $verification->storeDocument($teacher->fresh(), 'id', 'passport', UploadedFile::fake()->image('p.jpg'));

        Livewire::test(ViewTeacher::class, ['record' => $teacher->getRouteKey()])
            ->assertSee('فتح: جواز السفر')->assertSee('مبرمج وأعطي دروساً')->assertSee('teacher-documents');
        Livewire::test(ListTeachers::class)->assertCanSeeTableRecords([$teacher]);
    }
}
