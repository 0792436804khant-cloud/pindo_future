<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\User;
use App\Services\Streaming\LiveKitTokenService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class LiveKitTokenTest extends TestCase
{
    use RefreshDatabase;

    protected User $teacher;
    protected string $teacherToken;
    protected User $student;
    protected string $studentToken;
    protected ClassroomSession $session;
    protected LiveKitTokenService $tokenService;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();

        $this->teacher = User::where('email', 'teacher.demo@pindofuture.com')->first();
        $this->teacherToken = $this->teacher->createToken('TeacherDevice')->plainTextToken;

        $this->student = User::where('email', 'student.demo@pindofuture.com')->first();
        $this->studentToken = $this->student->createToken('StudentDevice')->plainTextToken;

        $this->session = $this->teacher->classroomSessions()->create([
            'title' => 'WebRTC SFU Live Class',
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'max_participants' => 30000,
        ]);

        $this->tokenService = new LiveKitTokenService();
    }

    /**
     * Test host teacher receives publisher and room admin token.
     */
    public function test_teacher_receives_publisher_and_admin_token(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('participant.role', 'teacher')
            ->assertJsonPath('participant.can_publish', true)
            ->assertJsonPath('participant.can_subscribe', true)
            ->assertJsonStructure(['token', 'server_url', 'session', 'participant']);

        $jwt = $response->json('token');
        $claims = $this->tokenService->validateToken($jwt);

        $this->assertEquals($this->session->session_id, $claims['video']['room']);
        $this->assertTrue($claims['video']['canPublish']);
        $this->assertTrue($claims['video']['canSubscribe']);
        $this->assertTrue($claims['video']['roomAdmin']);
    }

    /**
     * Test student receives subscriber-only token when session is active.
     */
    public function test_student_receives_subscriber_token_when_live(): void
    {
        // Teacher starts the session
        $this->session->start();

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('participant.role', 'student')
            ->assertJsonPath('participant.can_publish', false)
            ->assertJsonPath('participant.can_subscribe', true);

        $jwt = $response->json('token');
        $claims = $this->tokenService->validateToken($jwt);

        $this->assertEquals($this->session->session_id, $claims['video']['room']);
        $this->assertFalse($claims['video']['canPublish']); // Cannot stream video/mic by default
        $this->assertTrue($claims['video']['canSubscribe']);
        $this->assertFalse($claims['video']['roomAdmin']);
    }

    /**
     * Test student cannot enter before teacher starts the room.
     */
    public function test_student_cannot_generate_token_for_scheduled_session(): void
    {
        // Session is still scheduled
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(422)
            ->assertJsonPath('status', 'error')
            ->assertJsonPath('message', 'The classroom session has not started yet. Please wait for the instructor.');
    }

    /**
     * Test teacher CAN enter scheduled session early to verify equipment.
     */
    public function test_host_teacher_can_enter_scheduled_session_early(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success');
    }

    /**
     * Test token generation fails if session has ended.
     */
    public function test_cannot_generate_token_for_ended_session(): void
    {
        $this->session->end();

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(422)
            ->assertJsonPath('status', 'error');
    }

    /**
     * Test guest attendee can receive subscriber token for active session.
     */
    public function test_guest_attendee_receives_token_for_active_session(): void
    {
        $this->session->start();

        // No Authorization header, guest attendee
        $response = $this->postJson("/api/v1/sessions/{$this->session->session_id}/token", [
            'participant_name' => 'Guest Learner Bob',
        ]);

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('participant.role', 'guest')
            ->assertJsonPath('participant.can_publish', false)
            ->assertJsonPath('participant.can_subscribe', true);

        $jwt = $response->json('token');
        $claims = $this->tokenService->validateToken($jwt);

        $this->assertEquals('Guest Learner Bob', $claims['name']);
        $this->assertFalse($claims['video']['canPublish']);
    }

    /**
     * Test token verification endpoint.
     */
    public function test_token_verification_endpoint(): void
    {
        $this->session->start();

        $generateResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $validToken = $generateResponse->json('token');

        // 1. Verify valid token
        $verifyResponse = $this->postJson("/api/v1/sessions/{$this->session->session_id}/token/verify", [
            'token' => $validToken,
        ]);

        $verifyResponse->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('valid', true);

        // 2. Tampered token fails verification
        $tamperedToken = $validToken . 'tampered';
        $tamperedResponse = $this->postJson("/api/v1/sessions/{$this->session->session_id}/token/verify", [
            'token' => $tamperedToken,
        ]);

        $tamperedResponse->assertStatus(422)
            ->assertJsonPath('status', 'error')
            ->assertJsonPath('valid', false);
    }

    /**
     * Test student token contains anti-piracy watermark text.
     */
    public function test_student_token_contains_watermark_text(): void
    {
        $this->session->start();

        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success');

        $watermark = $response->json('participant.watermark_text');
        $this->assertNotEmpty($watermark);
        $this->assertStringContainsString($this->student->name, $watermark);
    }

    /**
     * Test cohort live session blocks unenrolled student without session credits.
     */
    public function test_cohort_session_blocks_unenrolled_student_without_credits(): void
    {
        $cohort = \App\Models\StudyCohort::create([
            'cohort_code' => 'COH-TEST-99',
            'teacher_id' => $this->teacher->id,
            'name' => 'BAC Math VIP Cohort',
            'subject' => 'Mathématiques',
            'academic_level' => '3AS',
            'stream' => 'Mathématiques',
            'max_students' => 50,
            'monthly_price' => 3000,
            'is_active' => true,
        ]);

        $cohortSession = $this->teacher->classroomSessions()->create([
            'title' => 'Cohort Differential Equations Live',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'cohort_id' => $cohort->id,
            'max_participants' => 100,
        ]);

        // Unenrolled student with 0 credits tries to join
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$cohortSession->session_id}/token");

        $response->assertStatus(403)
            ->assertJsonPath('status', 'error')
            ->assertJsonPath('requires_enrollment', true)
            ->assertJsonPath('cohort_id', $cohort->id);
    }

    /**
     * Test cohort live session allows enrolled student or student with session credit.
     */
    public function test_cohort_session_allows_enrolled_student_and_credits_deduction(): void
    {
        $cohort = \App\Models\StudyCohort::create([
            'cohort_code' => 'COH-TEST-100',
            'teacher_id' => $this->teacher->id,
            'name' => 'BAC Sciences Cohort',
            'subject' => 'Sciences',
            'academic_level' => '3AS',
            'stream' => 'Sciences Expérimentales',
            'max_students' => 50,
            'monthly_price' => 3500,
            'is_active' => true,
        ]);

        $cohortSession = $this->teacher->classroomSessions()->create([
            'title' => 'Cohort Genetics Live Session',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'cohort_id' => $cohort->id,
            'max_participants' => 100,
        ]);

        // Give student 2 session credits in ledger
        \App\Models\CreditLedger::create([
            'student_id' => $this->student->id,
            'type' => 'voucher_grant',
            'credits_amount' => 2,
            'balance_after' => 2,
            'notes' => 'Test voucher credit',
        ]);

        $this->assertEquals(2, \App\Models\CreditLedger::getStudentBalance($this->student->id));

        // Now student requests LiveKit token
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$cohortSession->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('participant.role', 'student');

        // Verify 1 credit was deducted
        $this->assertEquals(1, \App\Models\CreditLedger::getStudentBalance($this->student->id));

        // Re-requesting token does not deduct a second credit for same session
        $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->postJson("/api/v1/sessions/{$cohortSession->session_id}/token");

        $this->assertEquals(1, \App\Models\CreditLedger::getStudentBalance($this->student->id));
    }

    private function liveCohortSession(\App\Models\StudyCohort $cohort): ClassroomSession
    {
        return $this->teacher->classroomSessions()->create([
            'title' => 'Cohort live',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'cohort_id' => $cohort->id,
            'max_participants' => 100,
        ]);
    }

    private function cohort(): \App\Models\StudyCohort
    {
        return \App\Models\StudyCohort::create([
            'cohort_code' => 'COH-REJOIN',
            'teacher_id' => $this->teacher->id,
            'name' => 'Rejoin cohort',
            'subject' => 'Sciences',
            'academic_level' => '3AS',
            'max_students' => 50,
            'monthly_price' => 3500,
            'is_active' => true,
        ]);
    }

    public function test_a_student_returns_to_the_class_their_last_credit_paid_for(): void
    {
        $cohort = $this->cohort();
        $paid = $this->liveCohortSession($cohort);
        $other = $this->liveCohortSession($cohort);
        \App\Models\CreditLedger::create([
            'student_id' => $this->student->id,
            'type' => 'voucher_grant',
            'credits_amount' => 1,
            'balance_after' => 1,
        ]);
        $this->actingAs($this->student, 'sanctum');

        $this->postJson("/api/v1/sessions/{$paid->session_id}/token")->assertOk();
        $this->assertEquals(0, \App\Models\CreditLedger::getStudentBalance($this->student->id));

        // The connection dropped: same class again, nothing more to pay.
        $this->postJson("/api/v1/sessions/{$paid->session_id}/token")->assertOk();
        $this->assertEquals(0, \App\Models\CreditLedger::getStudentBalance($this->student->id));

        $this->postJson("/api/v1/sessions/{$other->session_id}/token")->assertStatus(403);
    }

    public function test_a_student_returns_to_the_last_session_of_their_quota_only(): void
    {
        $cohort = $this->cohort();
        $last = $this->liveCohortSession($cohort);
        $next = $this->liveCohortSession($cohort);
        \App\Models\CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'live_access' => true,
            'sessions_quota' => 8,
            'sessions_attended' => 7,
            'joined_at' => now(),
        ]);
        $this->actingAs($this->student, 'sanctum');

        $this->postJson("/api/v1/sessions/{$last->session_id}/token")->assertOk();
        $this->postJson("/api/v1/sessions/{$last->session_id}/attendance/join")->assertOk();
        $this->postJson("/api/v1/sessions/{$last->session_id}/token")->assertOk();

        // The next session is beyond the quota, even if the attendance endpoint is called first.
        $this->postJson("/api/v1/sessions/{$next->session_id}/token")->assertStatus(403);
        $this->postJson("/api/v1/sessions/{$next->session_id}/attendance/join");
        $this->postJson("/api/v1/sessions/{$next->session_id}/token")
            ->assertStatus(403)
            ->assertJsonPath('requires_renewal', true);
    }

    public function test_token_response_never_lets_an_app_start_a_4k_or_1080p_camera(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/sessions/{$this->session->session_id}/token");

        $response->assertStatus(200)
            ->assertJsonPath('streaming_policy.provider', 'livekit')
            ->assertJsonPath('streaming_policy.hardware_acceleration', true)
            // No line reaches these speeds: apps up to 1.0.11 therefore start at 720p.
            ->assertJsonPath('streaming_policy.min_upload_mbps_for_4k', 1000)
            ->assertJsonPath('streaming_policy.min_upload_mbps_for_1080', 1000)
            ->assertJsonPath('streaming_policy.smart_split.camera.width', 1280)
            ->assertJsonPath('streaming_policy.smart_split.camera.height', 720)
            ->assertJsonPath('streaming_policy.smart_split.camera.fps', 30)
            ->assertJsonPath('streaming_policy.smart_split.screen_share.width', 1920)
            ->assertJsonPath('streaming_policy.smart_split.screen_share.height', 1080)
            ->assertJsonPath('streaming_policy.smart_split.screen_share.fps', 15)
            ->assertJsonPath('streaming_policy.abr_layers', ['1080p', '720p', '360p']);
    }

    public function test_network_probe_requires_auth_and_reports_upload_thresholds(): void
    {
        $this->postJson('/api/v1/sessions/network-probe', ['payload' => 'abc'])
            ->assertStatus(401);

        $sample = str_repeat('Pindo4KProbe', 1024);
        $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson('/api/v1/sessions/network-probe', ['payload' => $sample])
            ->assertOk()
            ->assertJsonPath('data.bytes_received', strlen($sample))
            ->assertJsonPath('data.recommended_max_preset', 'high_hd');
    }
}
