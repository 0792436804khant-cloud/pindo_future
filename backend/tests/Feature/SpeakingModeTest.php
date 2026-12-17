<?php

namespace Tests\Feature;

use App\Models\AdminAuditLog;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\SessionSpeakingGrant;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use App\Services\Streaming\LiveKitTokenService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class SpeakingModeTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    private StudyCohort $cohort;

    private ClassroomSession $session;

    /** @var list<User> */
    private array $students = [];

    /** Identities LiveKit reports as connected to the room. */
    private array $inRoom = [];

    private int $events = 0;

    /** How LiveKit answers UpdateParticipant: 'ok', 'down' (HTTP 500) or 'absent' (Twirp not_found). */
    private string $livekit = 'ok';

    protected function setUp(): void
    {
        parent::setUp();
        Http::fake(function (Request $request) {
            if (str_ends_with($request->url(), '/twirp/livekit.RoomService/ListParticipants')) {
                return Http::response(['participants' => array_map(
                    fn ($identity, $i) => ['identity' => $identity, 'joinedAt' => (string) (1000 + $i)],
                    $this->inRoom,
                    array_keys($this->inRoom),
                )]);
            }

            if (str_ends_with($request->url(), '/twirp/livekit.RoomService/UpdateParticipant')) {
                return match ($this->livekit) {
                    'down' => Http::response(['code' => 'internal', 'msg' => 'boom'], 500),
                    'absent' => Http::response(['code' => 'not_found', 'msg' => 'participant not found'], 404),
                    default => Http::response([]),
                };
            }

            return Http::response([]);
        });

        $this->teacher = User::create(['name' => 'T', 'email' => 't@example.com', 'password' => 'Password123!', 'role' => 'teacher']);
        $this->cohort = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => 'C', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        for ($i = 1; $i <= 8; $i++) {
            $this->students[] = $this->member("s{$i}@example.com");
        }
        $this->session = ClassroomSession::create([
            'session_id' => 'SES_TALK', 'user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'حصة محادثة',
            'status' => ClassroomSession::STATUS_ACTIVE, 'started_at' => now(), 'settings' => ['allow_chat' => true],
        ]);
    }

    private function member(string $email): User
    {
        $student = User::create(['name' => $email, 'email' => $email, 'password' => 'Password123!', 'role' => 'student']);
        CohortMember::create([
            'cohort_id' => $this->cohort->id, 'student_id' => $student->id, 'status' => 'active',
            'library_access' => true, 'sessions_quota' => 4, 'sessions_attended' => 0, 'joined_at' => now()->subDay(),
        ]);

        return $student;
    }

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withHeader('Authorization', 'Bearer ' . $user->createToken('t')->plainTextToken);
    }

    private function grant(User $student, ?User $actor = null)
    {
        return $this->as($actor ?? $this->teacher)
            ->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/grants', ['student_id' => $student->id]);
    }

    private function permissionCalls(): array
    {
        return Http::recorded(fn (Request $r) => str_ends_with($r->url(), '/twirp/livekit.RoomService/UpdateParticipant'))
            ->map(fn ($pair) => $pair[0]->data())
            ->values()
            ->all();
    }

    private function webhook(string $type, array $extra = []): void
    {
        app(LiveOpsService::class)->recordEvent([
            'id' => 'EV_' . ++$this->events,
            'event' => $type,
            'createdAt' => now()->timestamp,
            'room' => ['name' => 'SES_TALK', 'numParticipants' => 2],
        ] + $extra);
    }

    public function test_the_teacher_opens_a_microphone_with_the_full_permission(): void
    {
        $student = $this->students[0];

        $this->grant($student)
            ->assertOk()
            ->assertJsonPath('speaking.open_count', 1)
            ->assertJsonPath('speaking.max_open_mics', 6)
            ->assertJsonPath('speaking.grants.0.identity', "student_{$student->id}");

        $this->assertSame([[
            'room' => 'SES_TALK',
            'identity' => "student_{$student->id}",
            'permission' => [
                'can_subscribe' => true,
                'can_publish' => true,
                'can_publish_data' => true,
                'can_publish_sources' => ['MICROPHONE'],
            ],
        ]], $this->permissionCalls());
        $this->assertTrue(AdminAuditLog::where('action', 'speaking.grant')->where('actor_id', $this->teacher->id)->exists());
    }

    public function test_opening_the_same_microphone_twice_keeps_one_grant(): void
    {
        $this->grant($this->students[0])->assertOk();
        $this->grant($this->students[0])->assertOk()->assertJsonPath('speaking.open_count', 1);

        $this->assertSame(1, SessionSpeakingGrant::count());
        $this->assertSame(1, AdminAuditLog::where('action', 'speaking.grant')->count());
    }

    public function test_only_the_session_teacher_can_open_microphones(): void
    {
        $otherTeacher = User::create(['name' => 'O', 'email' => 'o@example.com', 'password' => 'Password123!', 'role' => 'teacher']);

        $this->grant($this->students[0], $otherTeacher)->assertForbidden();
        $this->grant($this->students[0], $this->students[0])->assertForbidden();
        $this->grant($this->students[1], $this->students[0])->assertForbidden();
        $this->as($this->students[0])->patchJson('/api/v1/teacher/sessions/SES_TALK/speaking', ['enabled' => false])->assertForbidden();
        $this->flushHeaders();
        $this->app['auth']->forgetGuards();
        $this->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/open-all')->assertUnauthorized();

        $this->assertSame(0, SessionSpeakingGrant::count());
        $this->assertSame([], $this->permissionCalls());
    }

    public function test_a_student_outside_the_cohort_cannot_be_given_a_microphone(): void
    {
        $outsider = User::create(['name' => 'X', 'email' => 'x@example.com', 'password' => 'Password123!', 'role' => 'student']);

        $this->grant($outsider)->assertStatus(422)->assertJsonPath('code', 'not_participant');
        $this->assertSame(0, SessionSpeakingGrant::count());
    }

    public function test_the_seventh_microphone_is_refused(): void
    {
        foreach (array_slice($this->students, 0, 6) as $student) {
            $this->grant($student)->assertOk();
        }

        $this->grant($this->students[6])->assertStatus(409)->assertJsonPath('code', 'limit_reached');
        $this->assertSame(6, SessionSpeakingGrant::active()->count());
        $this->assertCount(6, $this->permissionCalls());
    }

    public function test_closing_a_microphone_removes_the_right_to_publish(): void
    {
        $student = $this->students[0];
        $this->grant($student)->assertOk();

        $this->as($this->teacher)
            ->deleteJson("/api/v1/teacher/sessions/SES_TALK/speaking/grants/{$student->id}")
            ->assertOk()
            ->assertJsonPath('speaking.open_count', 0);

        $last = $this->permissionCalls()[1];
        $this->assertFalse($last['permission']['can_publish']);
        $this->assertSame([], $last['permission']['can_publish_sources']);
        $this->assertTrue($last['permission']['can_subscribe']);
        $this->assertNotNull(SessionSpeakingGrant::sole()->revoked_at);
        $this->assertTrue(AdminAuditLog::where('action', 'speaking.revoke')->exists());
    }

    public function test_open_all_respects_the_limit_in_join_order(): void
    {
        $this->inRoom = array_merge(["teacher_{$this->teacher->id}"], array_map(fn (User $s) => "student_{$s->id}", $this->students));

        $response = $this->as($this->teacher)->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/open-all')->assertOk();

        $ids = array_map(fn (User $s) => $s->id, $this->students);
        $response->assertJsonPath('speaking.open_count', 6)
            ->assertJsonPath('speaking.opened', array_slice($ids, 0, 6))
            ->assertJsonPath('speaking.skipped', array_slice($ids, 6));
    }

    public function test_open_all_is_refused_in_large_classes(): void
    {
        $this->inRoom = array_map(fn ($i) => "student_{$i}", range(1000, 1030));

        $this->as($this->teacher)->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/open-all')
            ->assertStatus(409)
            ->assertJsonPath('code', 'too_many_students');
        $this->assertSame(0, SessionSpeakingGrant::count());
    }

    public function test_close_all_closes_every_microphone(): void
    {
        $this->grant($this->students[0]);
        $this->grant($this->students[1]);

        $this->as($this->teacher)->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/close-all')
            ->assertOk()
            ->assertJsonPath('speaking.open_count', 0);
        $this->assertSame(2, SessionSpeakingGrant::where('reason', SessionSpeakingGrant::REASON_CLOSE_ALL)->count());
    }

    public function test_turning_speaking_mode_off_closes_mics_and_refuses_new_ones(): void
    {
        $this->grant($this->students[0]);

        $this->as($this->teacher)->patchJson('/api/v1/teacher/sessions/SES_TALK/speaking', ['enabled' => false])
            ->assertOk()
            ->assertJsonPath('speaking.enabled', false)
            ->assertJsonPath('speaking.open_count', 0);
        $this->grant($this->students[1])->assertStatus(409)->assertJsonPath('code', 'speaking_disabled');

        $this->as($this->teacher)->patchJson('/api/v1/teacher/sessions/SES_TALK/speaking', ['enabled' => true])->assertOk();
        $this->grant($this->students[1])->assertOk();
    }

    public function test_a_reconnecting_student_gets_back_only_an_open_microphone(): void
    {
        [$granted, $revoked, $never] = $this->students;
        $this->grant($granted);
        $this->grant($revoked);
        $this->as($this->teacher)->deleteJson("/api/v1/teacher/sessions/SES_TALK/speaking/grants/{$revoked->id}");
        $before = count($this->permissionCalls());

        foreach ([$granted, $revoked, $never] as $student) {
            $this->webhook('participant_joined', ['participant' => ['identity' => "student_{$student->id}", 'sid' => "PA_{$student->id}"]]);
        }

        $calls = array_slice($this->permissionCalls(), $before);
        $this->assertCount(1, $calls);
        $this->assertSame("student_{$granted->id}", $calls[0]['identity']);
        $this->assertTrue($calls[0]['permission']['can_publish']);
    }

    public function test_the_student_sync_reapplies_only_their_own_grant(): void
    {
        $this->grant($this->students[0]);

        $this->as($this->students[0])->postJson('/api/v1/sessions/SES_TALK/speaking/sync')
            ->assertOk()->assertJsonPath('speaking.granted', true);
        $this->as($this->students[1])->postJson('/api/v1/sessions/SES_TALK/speaking/sync')
            ->assertOk()->assertJsonPath('speaking.granted', false);

        $outsider = User::create(['name' => 'X', 'email' => 'x@example.com', 'password' => 'Password123!', 'role' => 'student']);
        $this->as($outsider)->postJson('/api/v1/sessions/SES_TALK/speaking/sync')->assertForbidden();
    }

    public function test_ending_the_session_closes_every_grant(): void
    {
        $this->grant($this->students[0]);
        $this->grant($this->students[1]);

        $this->session->end();

        $this->assertSame(0, SessionSpeakingGrant::active()->count());
        $this->assertSame(2, SessionSpeakingGrant::where('reason', SessionSpeakingGrant::REASON_SESSION_ENDED)->count());
        $this->grant($this->students[2])->assertStatus(409)->assertJsonPath('code', 'session_ended');
    }

    public function test_the_room_closing_closes_every_grant(): void
    {
        $this->grant($this->students[0]);

        $this->webhook('room_finished');

        $this->assertSame(0, SessionSpeakingGrant::active()->count());
    }

    public function test_students_still_join_listen_only(): void
    {
        $token = app(LiveKitTokenService::class)->createStudentToken($this->session, $this->students[0]);
        $this->assertFalse($token['can_publish']);

        $this->grant($this->students[0]);
        $token = app(LiveKitTokenService::class)->createStudentToken($this->session, $this->students[0]);
        $this->assertFalse($token['can_publish']);

        $this->as($this->teacher)->postJson('/api/v1/sessions/SES_TALK/token')
            ->assertOk()
            ->assertJsonPath('session.speaking.enabled', true)
            ->assertJsonPath('session.speaking.max_open_mics', 6)
            ->assertJsonPath('session.speaking.open_all_max_students', 30);
    }

    public function test_a_livekit_failure_keeps_the_previous_state_and_says_so(): void
    {
        $student = $this->students[0];
        $this->livekit = 'down';

        $this->grant($student)->assertStatus(502)->assertJsonPath('code', 'livekit_failed');
        $this->assertSame(0, SessionSpeakingGrant::count());
        $this->assertFalse(AdminAuditLog::where('action', 'speaking.grant')->exists());

        $this->livekit = 'ok';
        $this->grant($student)->assertOk();
        $this->livekit = 'down';
        $this->as($this->teacher)->deleteJson("/api/v1/teacher/sessions/SES_TALK/speaking/grants/{$student->id}")
            ->assertStatus(502);
        // Still open on both sides: the teacher can try again.
        $this->assertSame(1, SessionSpeakingGrant::active()->count());
    }

    public function test_a_student_not_connected_yet_gets_the_microphone_on_arrival(): void
    {
        $student = $this->students[0];
        $this->livekit = 'absent';

        $this->grant($student)->assertOk()->assertJsonPath('speaking.open_count', 1);

        $this->livekit = 'ok';
        $before = count($this->permissionCalls());
        $this->webhook('participant_joined', ['participant' => ['identity' => "student_{$student->id}", 'sid' => 'PA_1']]);
        $this->assertCount($before + 1, $this->permissionCalls());
    }

    public function test_an_admin_who_is_not_the_teacher_cannot_open_microphones(): void
    {
        $admin = User::create(['name' => 'A', 'email' => 'a@example.com', 'password' => 'Password123!', 'role' => 'admin']);

        $this->grant($this->students[0], $admin)->assertForbidden();
    }

    public function test_the_teacher_rejoining_changes_no_permission(): void
    {
        $this->grant($this->students[0]);
        $before = count($this->permissionCalls());

        $this->webhook('participant_joined', ['participant' => ['identity' => "teacher_{$this->teacher->id}", 'sid' => 'PA_T']]);

        $this->assertCount($before, $this->permissionCalls());
    }

    public function test_open_all_leaves_already_open_microphones_alone(): void
    {
        $this->grant($this->students[0]);
        $this->inRoom = array_map(fn (User $s) => "student_{$s->id}", array_slice($this->students, 0, 3));

        $this->as($this->teacher)->postJson('/api/v1/teacher/sessions/SES_TALK/speaking/open-all')
            ->assertOk()
            ->assertJsonPath('speaking.open_count', 3)
            ->assertJsonPath('speaking.opened', [$this->students[1]->id, $this->students[2]->id]);
        $this->assertSame(3, SessionSpeakingGrant::count());
    }
}
