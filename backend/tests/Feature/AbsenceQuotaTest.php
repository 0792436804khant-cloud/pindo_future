<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\TeacherPerformanceService;
use App\Services\Cohorts\SessionQuotaService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Laravel\Sanctum\Sanctum;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** An absence uses a class of the student's quota, unless it was the teacher who did not come. */
class AbsenceQuotaTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $teacher;
    private User $came;
    private User $missed;
    private StudyCohort $cohort;
    private int $events = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->travelTo(Carbon::parse('2027-01-10 16:00:00'));
        $this->teacher = $this->makeUser('teacher');
        $this->came = $this->makeUser('student');
        $this->missed = $this->makeUser('student');
        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'monthly_price' => 2500, 'live_sessions_price' => 2500, 'library_price' => 0, 'bundle_price' => 2500,
            'include_library' => true, 'included_sessions_count' => 8, 'max_students' => 50,
        ]);
    }

    private function member(User $student, array $extra = []): CohortMember
    {
        return CohortMember::create($extra + [
            'cohort_id' => $this->cohort->id, 'student_id' => $student->id, 'status' => 'active', 'live_access' => true,
            'library_access' => true, 'sessions_quota' => 8, 'sessions_attended' => 0, 'joined_at' => now(), 'ends_at' => now()->addDays(25),
        ]);
    }

    private function connected(ClassroomSession $class, string $identity, int $minutes): void
    {
        foreach (['participant_joined' => 0, 'participant_left' => $minutes] as $type => $after) {
            app(LiveOpsService::class)->recordEvent([
                'id' => 'EV_'.++$this->events, 'event' => $type, 'createdAt' => now()->addMinutes($after)->timestamp,
                'room' => ['name' => $class->session_id, 'numParticipants' => 1],
                'participant' => ['identity' => $identity, 'sid' => "PA_{$identity}"],
            ]);
        }
    }

    /** One class of an hour, two hours from now: `$teacherMinutes` taught, `$present` entered. */
    private function hold(int $teacherMinutes = 60, array $present = [], array $extra = []): ClassroomSession
    {
        $this->travel(2)->hours();
        $class = ClassroomSession::create($extra + [
            'user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'حصة', 'status' => 'active',
            'started_at' => now(), 'scheduled_at' => now(), 'session_category' => 'regular', 'settings' => ['duration_minutes' => 60],
        ]);
        foreach ($present as $student) {
            $this->assertTrue(app(SessionQuotaService::class)->enter($class, $student));
            $this->connected($class, "student_{$student->id}", 60);
        }
        if ($teacherMinutes > 0) {
            $this->connected($class, "teacher_{$this->teacher->id}", $teacherMinutes);
        }

        return $class;
    }

    private function finish(ClassroomSession $class): void
    {
        $this->travel(60)->minutes();
        $class->fresh()->end();
        $this->settle();
        $this->assertNull($class->fresh()->quota_outcome, 'settled before the last events could arrive');
        $this->travel(11)->minutes();
        $this->settle();
    }

    private function settle(): void
    {
        $this->artisan('pindo:settle-classes')->assertSuccessful();
    }

    private function counts(CohortMember $member): array
    {
        $member->refresh();

        return [$member->sessions_attended, $member->sessions_absent];
    }

    public function test_a_class_that_was_taught_counts_once_for_everyone(): void
    {
        $present = $this->member($this->came);
        $absent = $this->member($this->missed);
        $class = $this->hold(60, [$this->came]);
        $this->finish($class);
        $this->settle();

        $this->assertSame('held', $class->fresh()->quota_outcome);
        $this->assertSame([1, 0], $this->counts($present));
        $this->assertSame([1, 1], $this->counts($absent));
        $this->assertSame(7, $absent->remainingSessions());

        Sanctum::actingAs($this->missed);
        $this->getJson("/api/v1/student/cohorts/{$this->cohort->id}/sessions")->assertOk()->assertJsonPath('sessions.0.status', 'غائب');
        $this->getJson('/api/v1/student/dashboard')->assertOk()
            ->assertJsonPath('data.enrolled_cohorts.0.remaining_sessions', 7)
            ->assertJsonPath('data.enrolled_cohorts.0.sessions_absent', 1)
            ->assertJsonPath('data.attendance', ['attendance_rate' => 0, 'attended_sessions' => 0, 'total_sessions' => 1]);

        Sanctum::actingAs($this->teacher);
        $sheet = $this->getJson("/api/v1/teacher/cohorts/{$this->cohort->id}/attendance")->assertOk()->json('data');
        $column = $sheet['sessions'][0]['id'];
        $this->assertSame('A', $sheet['records']["{$this->missed->id}_{$column}"]);
        $this->assertSame('P', $sheet['records']["{$this->came->id}_{$column}"]);
    }

    public function test_the_control_panel_tells_absences_from_classes_attended(): void
    {
        $this->member($this->missed);
        $this->finish($this->hold());

        $this->actingAs($this->superAdmin());
        $this->get("/control/cohorts/{$this->cohort->id}")->assertOk()->assertSee('1 (غاب 1)');
        $this->get("/control/students/{$this->missed->id}")->assertOk()->assertSee('1 (غاب 1)');
        $this->get('/control/subscriptions')->assertOk()->assertSee('غاب عن 1');
        $this->get("/control/teachers/{$this->teacher->id}")->assertOk()->assertSee('حصص غاب عنها الأستاذ');
    }

    public function test_when_the_teacher_does_not_come_nobody_loses_a_class(): void
    {
        $waited = $this->member($this->came);
        $absent = $this->member($this->missed);
        $class = $this->hold(4, [$this->came]); // opened the class and left
        $this->assertSame([1, 0], $this->counts($waited));
        $this->finish($class);

        $this->assertSame('not_held', $class->fresh()->quota_outcome);
        $this->assertSame([0, 0], $this->counts($waited));
        $this->assertSame([0, 0], $this->counts($absent));

        // A class that was never started at all.
        ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'حصة', 'status' => 'scheduled',
            'scheduled_at' => now()->addHour(), 'session_category' => 'regular', 'settings' => ['duration_minutes' => 60]]);
        $this->travel(1)->days();
        $this->settle();
        $this->assertSame([0, 0], $this->counts($absent));

        Sanctum::actingAs($this->came);
        $statuses = array_column($this->getJson("/api/v1/student/cohorts/{$this->cohort->id}/sessions")->assertOk()->json('sessions'), 'status');
        $this->assertSame(['لم تُعقد', 'لم تُعقد'], $statuses);
        $this->getJson('/api/v1/student/dashboard')->assertOk()->assertJsonPath('data.attendance.total_sessions', 0);
        $this->assertSame(2, app(TeacherPerformanceService::class)->card($this->teacher)['sessions_missed']);
    }

    public function test_only_subscriptions_that_covered_the_class_are_counted(): void
    {
        $member = fn (array $extra = []) => $this->member($this->makeUser('student'), $extra);
        $libraryOnly = $member(['live_access' => false]);
        $usedUp = $member(['sessions_attended' => 8]);
        $unlimited = $member(['sessions_quota' => 0]);
        $over = $member(['status' => 'suspended', 'ends_at' => now()->subDay()]);
        $endsAfter = $member(['ends_at' => now()->addHours(2)->addMinutes(30)]); // in the middle of the class

        $class = $this->hold();
        $this->travel(20)->minutes();
        $joinedLate = $member();
        $over->update(['status' => 'active', 'ends_at' => now()->addDays(30)]); // renewed during the class
        $usedUp->update(['sessions_quota' => 16]);
        $this->travel(-20)->minutes();
        $this->travel(40)->minutes();
        $this->artisan('pindo:expire-subscriptions')->assertSuccessful();
        $this->travel(-40)->minutes();
        $this->finish($class);

        $this->assertSame('suspended', $endsAfter->fresh()->status);
        $this->assertSame([1, 1], $this->counts($endsAfter));
        foreach ([[$libraryOnly, 0], [$usedUp, 8], [$unlimited, 0], [$over, 0], [$joinedLate, 0]] as [$untouched, $attended]) {
            $this->assertSame([$attended, 0], $this->counts($untouched));
        }
    }

    public function test_extra_classes_old_classes_and_silent_ones_take_nothing(): void
    {
        $member = $this->member($this->missed);
        $this->finish($this->hold(60, [], ['session_category' => 'extra_free']));
        $this->finish($silent = $this->hold(0)); // no event was ever received
        $this->assertSame('unknown', $silent->fresh()->quota_outcome);
        $old = $this->hold();
        $old->end();
        $old->forceFill(['quota_outcome' => 'before_rule'])->save();
        $this->travel(1)->hours();
        $this->settle();

        $this->assertSame([0, 0], $this->counts($member));
    }

    public function test_a_class_nobody_closed_is_settled_too(): void
    {
        $member = $this->member($this->missed);
        $class = $this->hold();
        $this->travel(2)->hours();
        $this->settle();
        $this->assertSame('active', $class->fresh()->status);
        $this->travel(3)->hours();
        $this->settle();

        $this->assertSame('held', $class->fresh()->quota_outcome);
        $this->assertSame([1, 1], $this->counts($member));
    }

    public function test_absences_that_use_up_the_quota_ask_for_the_renewal(): void
    {
        $member = $this->member($this->missed, ['sessions_quota' => 2]);
        $told = fn () => AppNotification::where('user_id', $this->missed->id)->where('type', 'like', 'subscription_%')->pluck('type')->all();

        $this->travelTo(Carbon::parse('2027-01-11 08:00:00'));
        $this->finish($this->hold());
        $this->assertSame([AppNotification::TYPE_SUBSCRIPTION_LOW], $told());
        $this->finish($this->hold());
        $this->assertSame([2, 2], $this->counts($member));
        $this->artisan('pindo:expire-subscriptions')->assertSuccessful();
        $this->assertSame([AppNotification::TYPE_SUBSCRIPTION_LOW, AppNotification::TYPE_SUBSCRIPTION_SESSIONS_USED], $told());
    }
}
