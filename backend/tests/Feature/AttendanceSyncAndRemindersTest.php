<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\ParentStudent;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Str;
use Tests\TestCase;

class AttendanceSyncAndRemindersTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();

        Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        Role::firstOrCreate(['name' => Role::STUDENT], ['label' => 'Student']);
        Role::firstOrCreate(['name' => Role::PARENT], ['label' => 'Parent']);
    }

    private function createUser(string $role, string $name = 'User'): User
    {
        $unique = Str::random(8);

        return User::create([
            'name' => $name,
            'email' => "u.{$unique}@example.com",
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }

    public function test_scheduled_sessions_auto_sync_to_attendance_chronologically_and_divide_by_paid_cycles(): void
    {
        $teacher = $this->createUser(Role::TEACHER, 'الأستاذ مهدي');
        $student = $this->createUser(Role::STUDENT, 'تلميذ 1');

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج 1',
            'subject' => 'الفيزياء',
            'academic_level' => '3AS',
            'included_sessions_count' => 2,
            'is_active' => true,
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'sessions_quota' => 2,
            'sessions_attended' => 0,
            'joined_at' => now(),
        ]);

        // Schedule a session for 3 days later first, then a session for tomorrow (out-of-order creation)
        $laterDate = now()->addDays(3)->setTime(18, 0);
        $tomorrowDate = now()->addDay()->setTime(18, 0);
        $dayAfterDate = now()->addDays(2)->setTime(16, 30);

        $this->actingAs($teacher)->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", [
            'title' => 'درس 3 (بعد 3 أيام)',
            'scheduled_at' => $laterDate->toIso8601String(),
        ])->assertStatus(201);

        $this->actingAs($teacher)->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", [
            'title' => 'درس 5 (غداً)',
            'scheduled_at' => $tomorrowDate->toIso8601String(),
        ])->assertStatus(201);

        // Also add a session directly from Attendance Sheet for day+2
        $this->actingAs($teacher)->postJson("/api/v1/teacher/cohorts/{$cohort->id}/attendance/sessions", [
            'label' => 'درس 2 (بعد غد)',
            'session_date' => $dayAfterDate->format('Y-m-d'),
            'session_time' => '16:30',
            'session_category' => 'regular',
        ])->assertStatus(201);

        // Query attendance sheet -> all 3 must appear sorted strictly chronologically & divided by cycle (2 per cycle)
        $attRes = $this->actingAs($teacher)->getJson("/api/v1/teacher/cohorts/{$cohort->id}/attendance");
        $attRes->assertStatus(200)
            ->assertJsonPath('data.cohort_quota.included_sessions_count', 2)
            ->assertJsonCount(1, 'data.students')
            ->assertJsonCount(3, 'data.sessions')
            ->assertJsonPath('data.sessions.0.label', 'درس 5 (غداً)')
            ->assertJsonPath('data.sessions.0.cycle_index', 1)
            ->assertJsonPath('data.sessions.1.label', 'درس 2 (بعد غد)')
            ->assertJsonPath('data.sessions.1.cycle_index', 1)
            ->assertJsonPath('data.sessions.2.label', 'درس 3 (بعد 3 أيام)')
            ->assertJsonPath('data.sessions.2.cycle_index', 2);

        // Confirm session added from Attendance Sheet ALSO exists in ClassroomSession & Teacher Calendar
        $this->assertDatabaseHas('classroom_sessions', [
            'cohort_id' => $cohort->id,
            'title' => 'درس 2 (بعد غد)',
        ]);
    }

    public function test_upcoming_session_reminders_notify_teacher_students_and_parents_before_start_without_duplicates(): void
    {
        $teacher = $this->createUser(Role::TEACHER, 'الأستاذ أمين');
        $student = $this->createUser(Role::STUDENT, 'ياسين');
        $parent = $this->createUser(Role::PARENT, 'الولي');

        ParentStudent::create([
            'parent_id' => $parent->id,
            'student_id' => $student->id,
            'status' => 'active',
        ]);

        $cohort = StudyCohort::create([
            'teacher_id' => $teacher->id,
            'name' => 'فوج النخبة',
            'subject' => 'الرياضيات',
            'academic_level' => '3AS',
            'is_active' => true,
        ]);

        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        // Session starting in 35 minutes (pre_1h window)
        $session = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'مراجعة الدوال الأسية',
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'scheduled_at' => now()->addMinutes(35),
        ]);

        // First run dispatches 1 reminder each to teacher, student, and parent (3 total)
        $this->artisan('pindo:send-session-reminders')->assertExitCode(0);

        $this->assertSame(1, AppNotification::where('user_id', $teacher->id)->count());
        $this->assertSame(1, AppNotification::where('user_id', $student->id)->count());
        $this->assertSame(1, AppNotification::where('user_id', $parent->id)->count());

        // Running again must NOT duplicate notifications for the same pre_1h window
        $this->artisan('pindo:send-session-reminders')->assertExitCode(0);

        $this->assertSame(1, AppNotification::where('user_id', $teacher->id)->count());
        $this->assertSame(1, AppNotification::where('user_id', $student->id)->count());
        $this->assertSame(1, AppNotification::where('user_id', $parent->id)->count());
    }
}
