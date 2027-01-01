<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\ParentStudent;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\GuardianLinkService;
use App\Services\Streaming\LiveKitTokenService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** Who may see a student's data, follow a student, or sign in. */
class PrivacyHardeningTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
    }

    private function cohort(User $teacher, array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + [
            'teacher_id' => $teacher->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS',
            'monthly_price' => 0, 'include_library' => true, 'is_active' => true,
        ]);
    }

    public function test_a_guardian_is_linked_only_with_the_secret_code(): void
    {
        $student = $this->makeUser('student');
        $stranger = $this->makeUser('parent');
        $guessable = [
            (string) $student->id,
            $student->email,
            $student->student_id,
            sprintf('PINDO-FAM-%04d', $student->id),
            sprintf('STU_%04d_2026', $student->id),
        ];

        foreach ($guessable as $i => $identifier) {
            $this->actingAs($stranger, 'sanctum')
                ->postJson('/api/v1/parent/link-child', ['linking_code' => $identifier])
                ->assertNotFound()
                ->assertJsonMissing(['email' => $student->email]);
            $this->postJson('/api/v1/auth/register', [
                'name' => 'Stranger', 'email' => "stranger{$i}@example.com", 'password' => 'Passw0rd!123',
                'password_confirmation' => 'Passw0rd!123', 'role' => 'parent', 'student_id' => $identifier,
            ])->assertUnprocessable()->assertJsonValidationErrors('student_id');
        }
        $this->assertSame(0, ParentStudent::count());

        $this->assertMatchesRegularExpression('/^PINDO-STU(-[A-HJ-NP-Z2-9]{4}){3}$/', $student->guardian_link_code);
        $this->actingAs($stranger, 'sanctum')
            ->postJson('/api/v1/parent/link-child', ['linking_code' => ' ' . strtolower($student->guardian_link_code)])
            ->assertCreated()
            ->assertJsonPath('child.id', $student->id);
        $this->assertDatabaseHas('app_notifications', ['user_id' => $student->id, 'type' => 'guardian_linked']);
        $this->assertNull(ParentStudent::first()->linking_code);
    }

    public function test_guessing_guardian_codes_is_slowed_down(): void
    {
        $this->actingAs($this->makeUser('parent'), 'sanctum');
        foreach (range(1, 10) as $i) {
            $this->postJson('/api/v1/parent/link-child', ['linking_code' => "PINDO-STU-{$i}"])->assertNotFound();
        }
        $this->postJson('/api/v1/parent/link-child', ['linking_code' => 'PINDO-STU-11'])->assertStatus(429);
    }

    public function test_a_student_removes_a_guardian_who_cannot_come_back_with_the_old_code(): void
    {
        $student = $this->makeUser('student');
        $guardian = $this->makeUser('parent', ['name' => 'شخص غريب']);
        $oldCode = $student->guardian_link_code;
        app(GuardianLinkService::class)->link($guardian, $student);

        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/guardians')
            ->assertOk()
            ->assertJsonPath('data.guardians.0.name', 'شخص غريب')
            ->assertJsonPath('data.guardian_link_code', $oldCode);

        $newCode = $this->deleteJson("/api/v1/student/guardians/{$guardian->id}")
            ->assertOk()
            ->assertJsonPath('data.guardians', [])
            ->json('data.guardian_link_code');
        $this->assertNotSame($oldCode, $newCode);
        $this->deleteJson("/api/v1/student/guardians/{$guardian->id}")->assertNotFound();

        $this->actingAs($guardian, 'sanctum');
        $this->getJson("/api/v1/parent/children/{$student->id}/academics")->assertForbidden();
        $this->postJson('/api/v1/parent/link-child', ['linking_code' => $oldCode])->assertNotFound();
        $this->postJson('/api/v1/parent/link-child', ['linking_code' => $newCode])->assertCreated();
    }

    public function test_a_guardian_cannot_remove_the_links_of_a_student(): void
    {
        $guardian = $this->makeUser('parent');
        $this->actingAs($guardian, 'sanctum')->getJson('/api/v1/student/guardians')->assertForbidden();
        $this->deleteJson("/api/v1/student/guardians/{$guardian->id}")->assertForbidden();
    }

    public function test_a_teacher_needs_the_exact_email_or_student_number_and_sees_no_contact_details(): void
    {
        $student = $this->makeUser('student', ['phone' => '0550112233']);
        $teacher = $this->makeUser('teacher');
        $cohort = $this->cohort($teacher);
        $cohort->forceFill(['free_status' => 'approved'])->saveQuietly();
        $this->actingAs($teacher, 'sanctum');

        foreach ([(string) $student->id, $student->guardian_link_code] as $identifier) {
            $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $identifier])->assertNotFound();
        }

        $added = $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $student->student_id])
            ->assertCreated()
            ->assertJsonPath('data.status', 'active')
            ->assertJsonPath('data.student.name', $student->name);
        $list = $this->getJson("/api/v1/teacher/cohorts/{$cohort->id}/members")->assertOk();
        $details = $this->getJson("/api/v1/teacher/cohorts/{$cohort->id}")->assertOk();
        foreach ([$added, $list, $details] as $response) {
            foreach (['0550112233', $student->email, $student->guardian_link_code] as $secret) {
                $this->assertStringNotContainsString($secret, $response->getContent());
            }
        }

        $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $student->email])->assertUnprocessable();
    }

    public function test_a_teacher_cannot_open_a_paid_cohort_without_payment(): void
    {
        $student = $this->makeUser('student');
        $teacher = $this->makeUser('teacher');
        $cohort = $this->cohort($teacher, ['live_sessions_price' => 2500, 'monthly_price' => 2500]);
        $session = ClassroomSession::create(['user_id' => $teacher->id, 'cohort_id' => $cohort->id, 'title' => 'حصة', 'status' => 'active', 'started_at' => now(), 'scheduled_at' => now()]);

        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $student->email])
            ->assertCreated()
            ->assertJsonPath('data.status', 'pending');
        // Asked twice, or while the receipt is being reviewed: a clear answer, not a server error.
        $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $student->email])->assertUnprocessable();

        $this->assertDatabaseHas('app_notifications', ['user_id' => $student->id, 'type' => 'cohort_invitation']);
        // A tap opens the teacher's page on this cohort.
        $invitation = \App\Models\AppNotification::where('user_id', $student->id)->where('type', 'cohort_invitation')->sole();
        $this->assertEquals(['cohort_id' => $cohort->id, 'teacher_id' => $cohort->teacher->teacher_id], $invitation->data);
        $this->assertSame(0, $cohort->fresh()->enrolled_count);
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/sessions/{$session->session_id}/token")->assertForbidden();
    }

    public function test_the_public_pages_do_not_show_teachers_emails(): void
    {
        $teacher = $this->makeUser('teacher', ['teacher_id' => 'TCH_PUBLIC', 'is_verified' => true]);

        foreach (['/api/v1/teachers', '/api/v1/teachers/TCH_PUBLIC/public'] as $url) {
            $response = $this->getJson($url)->assertOk();
            $this->assertStringContainsString($teacher->name, $response->getContent());
            $this->assertStringNotContainsString($teacher->email, $response->getContent());
        }
    }

    public function test_the_class_never_carries_the_guardian_code(): void
    {
        $this->configureLiveKit();
        $student = $this->makeUser('student');
        $session = ClassroomSession::create(['user_id' => $this->makeUser('teacher')->id, 'title' => 'حصة', 'status' => 'active', 'started_at' => now()]);

        $token = app(LiveKitTokenService::class)->createStudentToken($session, $student);
        $claims = base64_decode(strtr(explode('.', $token['token'])[1], '-_', '+/'));

        $this->assertStringNotContainsString($student->guardian_link_code, $claims . json_encode($token));
        $this->assertStringNotContainsString('watermark', $claims);
        $this->assertSame("{$student->name} • {$student->student_id}", $token['watermark_text']);
        $this->assertArrayNotHasKey('guardian_link_code', $student->toArray());
    }

    public function test_identity_cards_are_private_files(): void
    {
        $router = file_get_contents(base_path('server.php'));
        preg_match('/\$privateStorageFolders = \[(.*?)\]/', $router, $m);
        foreach (['receipts', 'recordings', 'materials', 'backups', 'institution_ids'] as $folder) {
            $this->assertStringContainsString("'{$folder}'", $m[1]);
        }
    }

    public function test_slow_password_guessing_from_many_addresses_is_stopped(): void
    {
        $user = $this->makeUser('student', ['password' => bcrypt('RightPass1!')]);
        $login = fn (int $i, string $password) => $this->withServerVariables(['REMOTE_ADDR' => "41.10.{$i}.1"])
            ->postJson('/api/v1/auth/login', ['email' => $user->email, 'password' => $password]);

        foreach (range(1, 30) as $i) {
            $login($i, 'wrong-password')->assertUnprocessable();
        }
        $login(31, 'RightPass1!')->assertStatus(429);
        $this->travel(16)->minutes();
        $login(32, 'RightPass1!')->assertOk();
    }

    public function test_the_super_admin_needs_two_factor_in_the_app_too(): void
    {
        $admin = $this->makeUser('admin', ['password' => bcrypt('RightPass1!')]);

        $this->postJson('/api/v1/auth/login', ['email' => $admin->email, 'password' => 'RightPass1!'])
            ->assertForbidden()
            ->assertJsonPath('two_factor_setup_required', true)
            ->assertJsonMissingPath('token');
    }

    public function test_sign_in_tokens_expire(): void
    {
        $user = $this->makeUser('student');
        $token = $user->createToken('phone')->plainTextToken;

        $this->withToken($token)->getJson('/api/v1/auth/me')->assertOk();
        $this->travel(181)->days();
        $this->app['auth']->forgetGuards();
        $this->withToken($token)->getJson('/api/v1/auth/me')->assertUnauthorized();
    }

    public function test_the_update_replaces_old_guardian_codes_and_keeps_existing_links(): void
    {
        $student = $this->makeUser('student');
        DB::table('users')->where('id', $student->id)->update(['guardian_link_code' => 'PINDO-STU-AB12C']);
        ParentStudent::create(['parent_id' => $this->makeUser('parent')->id, 'student_id' => $student->id, 'status' => 'active', 'linking_code' => 'STU_ABC123', 'linked_at' => now()]);

        (require database_path('migrations/2026_12_26_000039_replace_guardian_link_codes.php'))->up();

        $this->assertMatchesRegularExpression('/^PINDO-STU(-[A-HJ-NP-Z2-9]{4}){3}$/', $student->fresh()->guardian_link_code);
        $this->assertDatabaseHas('parent_student', ['student_id' => $student->id, 'status' => 'active', 'linking_code' => null]);
    }

    private function configureLiveKit(): void
    {
        config(['streaming.livekit.api_key' => 'test-key', 'streaming.livekit.api_secret' => str_repeat('x', 40), 'streaming.livekit.url' => 'wss://live.test']);
    }
}
