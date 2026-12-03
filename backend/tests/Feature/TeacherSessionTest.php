<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\Role;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class TeacherSessionTest extends TestCase
{
    use RefreshDatabase;

    protected User $teacher;
    protected string $teacherToken;
    protected User $student;
    protected string $studentToken;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();

        $this->teacher = User::where('email', 'teacher.demo@pindofuture.com')->first();
        $this->teacherToken = $this->teacher->createToken('TeacherDevice')->plainTextToken;

        $this->student = User::where('email', 'student.demo@pindofuture.com')->first();
        $this->studentToken = $this->student->createToken('StudentDevice')->plainTextToken;
    }

    /**
     * Test teacher can create dynamic classroom session with auto-generated Session ID.
     */
    public function test_teacher_can_create_dynamic_classroom_session(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson('/api/v1/teacher/sessions', [
                'title' => 'Quantum Mechanics & WebRTC SFU Scaling',
                'description' => 'A masterclass on scaling concurrent classroom sessions up to 30,000 users.',
                'max_participants' => 30000,
                'settings' => [
                    'allow_chat' => true,
                    'mute_on_entry' => true,
                ],
            ]);

        $response->assertStatus(201)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('session.title', 'Quantum Mechanics & WebRTC SFU Scaling')
            ->assertJsonPath('session.max_participants', 30000)
            ->assertJsonPath('session.status', 'scheduled')
            ->assertJsonPath('session.teacher.teacher_id', 'TCH_123');

        $sessionId = $response->json('session.session_id');
        $this->assertNotEmpty($sessionId);
        $this->assertStringStartsWith('SES_', $sessionId);

        $this->assertDatabaseHas('classroom_sessions', [
            'session_id' => $sessionId,
            'user_id' => $this->teacher->id,
            'max_participants' => 30000,
        ]);
    }

    /**
     * Test student is forbidden from creating classroom sessions.
     */
    public function test_student_cannot_create_classroom_session(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson('/api/v1/teacher/sessions', [
                'title' => 'Unauthorized Session',
            ]);

        $response->assertStatus(403)
            ->assertJsonPath('status', 'error');
    }

    /**
     * Test teacher can list their sessions.
     */
    public function test_teacher_can_list_their_sessions(): void
    {
        $this->teacher->classroomSessions()->create([
            'title' => 'Intro to Algorithms',
            'status' => 'scheduled',
        ]);

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson('/api/v1/teacher/sessions');

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonCount(2, 'data');
    }

    /**
     * Test teacher can transition session to live.
     */
    public function test_teacher_can_start_session(): void
    {
        $session = $this->teacher->classroomSessions()->create([
            'title' => 'Live Physics Lab',
            'status' => 'scheduled',
        ]);

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/sessions/{$session->session_id}/start");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('session.status', 'active')
            ->assertJsonPath('session.is_live', true);

        $this->assertEquals('active', $session->fresh()->status);
        $this->assertNotNull($session->fresh()->started_at);
    }

    /**
     * Test teacher can end a session.
     */
    public function test_teacher_can_end_session(): void
    {
        $session = $this->teacher->classroomSessions()->create([
            'title' => 'Calculus I',
            'status' => 'active',
            'started_at' => now(),
        ]);

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/sessions/{$session->session_id}/end");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('session.status', 'ended')
            ->assertJsonPath('session.is_live', false);

        $this->assertEquals('ended', $session->fresh()->status);
        $this->assertNotNull($session->fresh()->ended_at);
    }

    /**
     * Test cannot restart ended session.
     */
    public function test_cannot_restart_ended_session(): void
    {
        $session = $this->teacher->classroomSessions()->create([
            'title' => 'Ended Lecture',
            'status' => 'ended',
            'ended_at' => now(),
        ]);

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/sessions/{$session->session_id}/start");

        $response->assertStatus(422)
            ->assertJsonPath('status', 'error');
    }

    /**
     * Test attendee can look up session by Session ID.
     */
    public function test_attendee_can_lookup_session_by_session_id(): void
    {
        $session = $this->teacher->classroomSessions()->create([
            'title' => 'Open Masterclass',
            'status' => 'active',
            'started_at' => now(),
        ]);

        // Public lookup without authentication
        $response = $this->getJson("/api/v1/sessions/{$session->session_id}");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('session.session_id', $session->session_id)
            ->assertJsonPath('session.title', 'Open Masterclass')
            ->assertJsonPath('session.is_live', true)
            ->assertJsonPath('session.teacher.teacher_id', 'TCH_123');
    }

    /**
     * Test teacher platform profile and deep link retrieval and updates.
     */
    public function test_teacher_platform_profile_and_deep_link(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson('/api/v1/teacher/platform');

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('platform.teacher.teacher_id', 'TCH_123')
            ->assertJsonStructure(['platform' => ['teacher', 'platform', 'metrics']]);

        // Update platform bio and headline
        $updateResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->putJson('/api/v1/teacher/platform', [
                'headline' => 'Senior Computer Scientist & Educator',
                'bio' => 'Teaching cryptography and computation theory.',
                'website_url' => 'https://alanturing.org',
            ]);

        $updateResponse->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('platform.platform.headline', 'Senior Computer Scientist & Educator')
            ->assertJsonPath('platform.platform.website_url', 'https://alanturing.org');
    }

    /**
     * Test naive client timestamps with Algeria offset (+60m) normalize to UTC and unlock cleanly.
     */
    public function test_timezone_offset_normalizes_client_scheduled_time_to_utc(): void
    {
        $utcFromNaiveAlgiers = ClassroomSession::parseClientScheduledAt('2026-12-03T20:30:00.000', 60);
        $utcFromExplicitZ = ClassroomSession::parseClientScheduledAt('2026-12-03T19:30:00.000Z');

        $this->assertSame('2026-12-03 19:30:00', $utcFromNaiveAlgiers->format('Y-m-d H:i:s'));
        $this->assertSame('2026-12-03 19:30:00', $utcFromExplicitZ->format('Y-m-d H:i:s'));

        $session = $this->teacher->classroomSessions()->create([
            'title' => 'Algiers Evening Session',
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'scheduled_at' => $utcFromNaiveAlgiers,
        ]);

        // At 20:36 Algeria local time (19:36 UTC), a 20:30 local session must be open!
        $algiers2036InUtc = \Carbon\Carbon::create(2026, 12, 3, 19, 36, 0, 'UTC');
        $window = $session->getBroadcastWindow($algiers2036InUtc);
        $this->assertSame('open', $window['state']);
    }

    /**
     * Test chronological ordering, full update (PUT), and delete (DELETE) across teacher & student dashboards.
     */
    public function test_teacher_can_update_and_delete_session_with_chronological_student_sync(): void
    {
        $cohort = \App\Models\StudyCohort::create([
            'teacher_id' => $this->teacher->id,
            'name' => 'فوج الفيزياء',
            'subject' => 'Physics',
            'academic_level' => 'ثالثة ثانوي',
            'monthly_price_dzd' => 2500,
            'max_students' => 30,
            'is_active' => true,
        ]);

        $student = User::create([
            'name' => 'Student Sync',
            'email' => 'student.sync@pindofuture.com',
            'password' => \Illuminate\Support\Facades\Hash::make('password123'),
            'role' => 'student',
            'status' => 'active',
        ]);
        \App\Models\CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'live_access' => true,
            'sessions_quota' => 8,
            'sessions_attended' => 0,
        ]);

        $laterRes = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", [
                'title' => 'حصة متأخرة',
                'scheduled_at' => now()->addMinutes(90)->utc()->toIso8601String(),
                'duration_minutes' => 120,
            ]);
        $laterRes->assertStatus(201);
        $laterSessionId = $laterRes->json('data.session_id');

        $earlierRes = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", [
                'title' => 'حصة أبكر 20:35',
                'scheduled_at' => now()->addMinutes(40)->utc()->toIso8601String(),
                'duration_minutes' => 120,
            ]);
        $earlierRes->assertStatus(201);
        $earlierSessionId = $earlierRes->json('data.session_id');

        // Earlier scheduled session must appear first on teacher AND student dashboards
        $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson('/api/v1/teacher/dashboard')
            ->assertStatus(200)
            ->assertJsonPath('data.upcoming_session.session_id', $earlierSessionId);

        $studentDash = $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/student/dashboard');
        $studentDash->assertStatus(200)
            ->assertJsonPath('data.next_session.session_id', $earlierSessionId);
        $this->assertCount(2, $studentDash->json('data.enrolled_cohorts.0.upcoming_sessions'));

        // Teacher edits the later session to move it right into the open window (+5m from now)
        $updateRes = $this->actingAs($this->teacher, 'sanctum')
            ->putJson("/api/v1/teacher/sessions/{$laterSessionId}", [
                'title' => 'حصة معدلة عاجلة',
                'scheduled_at' => now()->addMinutes(5)->utc()->toIso8601String(),
                'duration_minutes' => 90,
                'allow_chat' => false,
            ]);
        $updateRes->assertStatus(200)
            ->assertJsonPath('data.title', 'حصة معدلة عاجلة');

        // Cache was invalidated so updated open session now leads Student dashboard immediately
        $this->actingAs($student, 'sanctum')
            ->getJson('/api/v1/student/dashboard')
            ->assertStatus(200)
            ->assertJsonPath('data.next_session.session_id', $laterSessionId)
            ->assertJsonPath('data.next_session.title', 'حصة معدلة عاجلة');

        // Edited session can start live right away
        $this->actingAs($this->teacher, 'sanctum')
            ->postJson("/api/v1/teacher/sessions/{$laterSessionId}/start")
            ->assertStatus(200)
            ->assertJsonPath('session.is_live', true);

        // Teacher deletes the extra session cleanly
        $this->actingAs($this->teacher, 'sanctum')
            ->deleteJson("/api/v1/teacher/sessions/{$earlierSessionId}")
            ->assertStatus(200)
            ->assertJsonPath('status', 'success');

        $this->assertDatabaseMissing('classroom_sessions', ['session_id' => $earlierSessionId]);
    }
}
