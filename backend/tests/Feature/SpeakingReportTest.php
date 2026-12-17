<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\SessionSpeakingStat;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

class SpeakingReportTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    private StudyCohort $cohort;

    private ClassroomSession $session;

    /** @var list<User> */
    private array $students = [];

    protected function setUp(): void
    {
        parent::setUp();
        Http::fake(fn () => Http::response([]));
        $this->travelTo(now()->startOfMinute());

        $this->teacher = User::create(['name' => 'T', 'email' => 't@example.com', 'password' => 'Password123!', 'role' => 'teacher']);
        $this->cohort = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => 'فوج المحادثة', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        foreach (['Amina', 'Yacine', 'Sara'] as $i => $name) {
            $student = User::create(['name' => $name, 'email' => "s{$i}@example.com", 'password' => 'Password123!', 'role' => 'student']);
            CohortMember::create([
                'cohort_id' => $this->cohort->id, 'student_id' => $student->id, 'status' => 'active',
                'library_access' => true, 'sessions_quota' => 4, 'sessions_attended' => 0, 'joined_at' => now()->subDay(),
            ]);
            $this->students[] = $student;
        }
        $this->session = $this->liveSession('SES_REP');
    }

    private function liveSession(string $id): ClassroomSession
    {
        return ClassroomSession::create([
            'session_id' => $id, 'user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'حصة',
            'status' => ClassroomSession::STATUS_ACTIVE, 'started_at' => now(), 'settings' => [],
        ]);
    }

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();

        return $this->withHeader('Authorization', 'Bearer ' . $user->createToken('t')->plainTextToken);
    }

    private function grant(User $student, string $session = 'SES_REP'): void
    {
        $this->as($this->teacher)
            ->postJson("/api/v1/teacher/sessions/{$session}/speaking/grants", ['student_id' => $student->id])
            ->assertOk();
    }

    private function revoke(User $student, string $session = 'SES_REP'): void
    {
        $this->as($this->teacher)
            ->deleteJson("/api/v1/teacher/sessions/{$session}/speaking/grants/{$student->id}")
            ->assertOk();
    }

    private function report(array $items, string $session = 'SES_REP')
    {
        return $this->as($this->teacher)->postJson("/api/v1/teacher/sessions/{$session}/speaking/activity", ['items' => $items]);
    }

    public function test_speaking_time_adds_up_within_the_time_allowed(): void
    {
        [$amina] = $this->students;
        $this->grant($amina);
        $this->travel(2)->minutes();
        $this->revoke($amina);

        $this->report([['student_id' => $amina->id, 'seconds' => 30]])->assertOk()->assertJsonPath('updated', 1);
        $this->report([['student_id' => $amina->id, 'seconds' => 40]])->assertOk();

        $this->as($this->teacher)->getJson('/api/v1/teacher/sessions/SES_REP/speaking/report')
            ->assertOk()
            ->assertJsonPath('report.students.0.name', 'Amina')
            ->assertJsonPath('report.students.0.grants_count', 1)
            ->assertJsonPath('report.students.0.allowed_seconds', 120)
            ->assertJsonPath('report.students.0.spoken_seconds', 70)
            ->assertJsonPath('report.totals.students_who_spoke', 1);
    }

    public function test_speaking_time_never_exceeds_the_time_allowed(): void
    {
        [$amina] = $this->students;
        $this->grant($amina);
        $this->travel(1)->minutes();
        $this->revoke($amina);

        $this->report([['student_id' => $amina->id, 'seconds' => 500]])->assertOk();

        $this->assertSame(60 + 15, SessionSpeakingStat::sole()->spoken_seconds);
    }

    public function test_students_never_given_the_word_are_ignored(): void
    {
        [, $yacine] = $this->students;
        $outsider = User::create(['name' => 'X', 'email' => 'x@example.com', 'password' => 'Password123!', 'role' => 'student']);

        $this->report([
            ['student_id' => $yacine->id, 'seconds' => 20],
            ['student_id' => $outsider->id, 'seconds' => 20],
        ])->assertOk()->assertJsonPath('updated', 0);

        $this->assertSame(0, SessionSpeakingStat::count());
    }

    public function test_late_measurements_after_the_class_are_refused(): void
    {
        [$amina] = $this->students;
        $this->grant($amina);
        $this->travel(1)->minutes();
        $this->session->end();

        $this->report([['student_id' => $amina->id, 'seconds' => 10]])->assertJsonPath('updated', 1);
        $this->travel(11)->minutes();
        $this->report([['student_id' => $amina->id, 'seconds' => 10]])->assertJsonPath('updated', 0);

        // The open grant was closed with the class: allowed time stops at the end.
        $this->as($this->teacher)->getJson('/api/v1/teacher/sessions/SES_REP/speaking/report')
            ->assertJsonPath('report.students.0.allowed_seconds', 60)
            ->assertJsonPath('report.students.0.spoken_seconds', 10);
    }

    public function test_the_measurements_are_validated(): void
    {
        $this->report([])->assertStatus(422);
        $this->report([['student_id' => 1, 'seconds' => 601]])->assertStatus(422);
        $this->report([['student_id' => 'x', 'seconds' => 3]])->assertStatus(422);
    }

    public function test_only_the_session_teacher_reports_and_reads(): void
    {
        $other = User::create(['name' => 'O', 'email' => 'o@example.com', 'password' => 'Password123!', 'role' => 'teacher']);
        [$amina] = $this->students;

        $this->as($other)->postJson('/api/v1/teacher/sessions/SES_REP/speaking/activity', ['items' => [['student_id' => $amina->id, 'seconds' => 5]]])
            ->assertForbidden();
        $this->as($other)->getJson('/api/v1/teacher/sessions/SES_REP/speaking/report')->assertForbidden();
        $this->as($amina)->getJson('/api/v1/teacher/sessions/SES_REP/speaking/report')->assertForbidden();
        $this->as($other)->getJson("/api/v1/teacher/cohorts/{$this->cohort->id}/speaking-report")->assertForbidden();
    }

    public function test_the_cohort_report_lists_every_member_across_sessions(): void
    {
        [$amina, $yacine, $sara] = $this->students;
        $this->grant($amina);
        $this->travel(1)->minutes();
        $this->revoke($amina);
        $this->report([['student_id' => $amina->id, 'seconds' => 40]]);
        $this->session->end();

        $this->liveSession('SES_REP2');
        $this->grant($amina, 'SES_REP2');
        $this->grant($yacine, 'SES_REP2');
        $this->travel(2)->minutes();
        $this->revoke($amina, 'SES_REP2');
        $this->revoke($yacine, 'SES_REP2');
        $this->report([['student_id' => $amina->id, 'seconds' => 50], ['student_id' => $yacine->id, 'seconds' => 20]], 'SES_REP2');

        $response = $this->as($this->teacher)->getJson("/api/v1/teacher/cohorts/{$this->cohort->id}/speaking-report")->assertOk();

        $response->assertJsonPath('report.sessions_count', 2)
            ->assertJsonCount(3, 'report.students')
            ->assertJsonPath('report.students.0.student_id', $amina->id)
            ->assertJsonPath('report.students.0.sessions_with_mic', 2)
            ->assertJsonPath('report.students.0.grants_count', 2)
            ->assertJsonPath('report.students.0.allowed_seconds', 180)
            ->assertJsonPath('report.students.0.spoken_seconds', 90)
            ->assertJsonPath('report.students.1.student_id', $yacine->id)
            ->assertJsonPath('report.students.1.spoken_seconds', 20)
            ->assertJsonPath('report.students.2.student_id', $sara->id)
            ->assertJsonPath('report.students.2.spoken_seconds', 0)
            ->assertJsonPath('report.students.2.sessions_with_mic', 0);
    }
}
