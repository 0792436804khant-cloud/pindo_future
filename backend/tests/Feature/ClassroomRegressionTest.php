<?php

namespace Tests\Feature;

use App\Models\ClassroomMessage;
use App\Models\ClassroomSession;
use App\Models\CreditLedger;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class ClassroomRegressionTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        foreach ([Role::ADMIN, Role::TEACHER, Role::STUDENT] as $role) {
            Role::firstOrCreate(['name' => $role], ['label' => $role]);
        }
    }

    private function makeUser(string $role): User
    {
        $slug = Str::random(8);

        return User::create([
            'name' => "User {$slug}",
            'email' => "user.{$slug}@example.com",
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }

    private function cohortSession(User $teacher, string $status): ClassroomSession
    {
        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id, 'name' => 'C', 'subject' => 'Math', 'academic_level' => '3AS',
        ]);

        return ClassroomSession::create([
            'session_id' => 'SES_REG_' . Str::upper(Str::random(6)),
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'Regression session',
            'status' => $status,
            'scheduled_at' => now(),
            'started_at' => $status === ClassroomSession::STATUS_ACTIVE ? now() : null,
        ]);
    }

    public function test_credit_is_not_charged_when_session_has_not_started(): void
    {
        $teacher = $this->makeUser(Role::TEACHER);
        $student = $this->makeUser(Role::STUDENT);
        $session = $this->cohortSession($teacher, ClassroomSession::STATUS_SCHEDULED);

        CreditLedger::create([
            'student_id' => $student->id, 'type' => 'credit_purchase', 'credits_amount' => 3, 'balance_after' => 3,
        ]);

        $this->actingAs($student, 'sanctum')
            ->postJson("/api/v1/sessions/{$session->session_id}/token")
            ->assertStatus(422);

        $this->assertSame(3, (int) CreditLedger::getStudentBalance($student->id));

        // Once the teacher starts the class, joining charges exactly one credit (idempotent on retry).
        $session->update(['status' => ClassroomSession::STATUS_ACTIVE, 'started_at' => now()]);
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/sessions/{$session->session_id}/token")->assertOk();
        $this->actingAs($student, 'sanctum')->postJson("/api/v1/sessions/{$session->session_id}/token")->assertOk();

        $this->assertSame(2, (int) CreditLedger::getStudentBalance($student->id));
    }

    public function test_session_chat_returns_latest_messages_in_chronological_order(): void
    {
        $teacher = $this->makeUser(Role::TEACHER);
        $session = $this->cohortSession($teacher, ClassroomSession::STATUS_ACTIVE);

        $base = now()->subHours(5);
        for ($i = 1; $i <= 105; $i++) {
            $msg = ClassroomMessage::create([
                'session_id' => $session->session_id, 'user_id' => $teacher->id, 'message' => "m{$i}",
            ]);
            $msg->forceFill(['created_at' => $base->copy()->addMinutes($i)])->save();
        }

        $messages = $this->actingAs($teacher, 'sanctum')
            ->getJson("/api/v1/sessions/{$session->session_id}/messages")
            ->assertOk()
            ->assertJsonPath('count', 100)
            ->json('messages');

        $this->assertSame('m6', $messages[0]['message']);
        $this->assertSame('m105', $messages[99]['message']);
    }

    public function test_token_issuance_fails_closed_when_livekit_secret_missing(): void
    {
        config(['streaming.livekit.api_secret' => null]);

        $teacher = $this->makeUser(Role::TEACHER);
        $session = $this->cohortSession($teacher, ClassroomSession::STATUS_ACTIVE);

        $this->actingAs($teacher, 'sanctum')
            ->postJson("/api/v1/sessions/{$session->session_id}/token")
            ->assertStatus(503)
            ->assertJsonMissingPath('token');
    }

    public function test_whiteboard_snapshot_requires_existing_session(): void
    {
        $teacher = $this->makeUser(Role::TEACHER);

        $this->actingAs($teacher, 'sanctum')
            ->postJson('/api/v1/sessions/SES_DOES_NOT_EXIST/whiteboard/snapshots', [
                'vector_data' => [['x' => 1, 'y' => 2]],
            ])
            ->assertStatus(404);
    }
}
