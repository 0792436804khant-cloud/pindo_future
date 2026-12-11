<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

/** A library subscriber sees only the recordings of lessons held on or after the day access began. */
class LibraryAccessSinceTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;
    private User $student;
    private StudyCohort $cohort;

    /** @var array<string, SessionRecording> */
    private array $recordings = [];

    protected function setUp(): void
    {
        parent::setUp();

        $this->teacher = User::create(['name' => 'Teacher', 'email' => 't@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::TEACHER]);
        $this->student = User::create(['name' => 'Student', 'email' => 's@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::STUDENT]);
        $this->cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => 'فوج الرياضيات', 'subject' => 'الرياضيات',
            'academic_level' => '3AS', 'included_sessions_count' => 8, 'is_active' => true, 'monthly_price' => 2000,
        ]);

        foreach (['nov' => '2026-11-12 18:00', 'dec' => '2026-12-20 18:00', 'jan' => '2027-01-15 18:00'] as $key => $date) {
            $session = ClassroomSession::create([
                'user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => "Lesson {$key}",
                'status' => ClassroomSession::STATUS_ENDED, 'scheduled_at' => $date,
            ]);
            $this->recordings[$key] = SessionRecording::create([
                'classroom_session_id' => $session->id, 'cohort_id' => $this->cohort->id, 'teacher_id' => $this->teacher->id,
                'title' => "Recording {$key}", 'video_storage_path' => "recordings/{$key}.mp4", 'is_published' => true,
            ]);
        }
    }

    protected function tearDown(): void
    {
        Carbon::setTestNow();
        parent::tearDown();
    }

    private function joinOn(string $date, bool $library = true): CohortMember
    {
        Carbon::setTestNow($date);

        return CohortMember::create([
            'cohort_id' => $this->cohort->id, 'student_id' => $this->student->id, 'status' => 'active',
            'live_access' => true, 'library_access' => $library, 'joined_at' => now(), 'ends_at' => now()->addMonths(3),
        ]);
    }

    public function test_january_subscriber_sees_only_january_recordings(): void
    {
        $this->joinOn('2027-01-10 09:00');
        Carbon::setTestNow('2027-01-20 09:00');
        $api = $this->actingAs($this->student, 'sanctum');

        $titles = collect($api->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library")->assertOk()->json('recordings'))->pluck('title');
        $this->assertSame(['Recording jan'], $titles->all());

        $api->getJson("/api/v1/student/recordings/{$this->recordings['nov']->id}/stream")
            ->assertForbidden()->assertJsonPath('reason', 'before_library_access');
        $api->getJson("/api/v1/student/recordings/{$this->recordings['dec']->id}/stream")->assertForbidden();
        $api->getJson("/api/v1/student/recordings/{$this->recordings['jan']->id}/stream")->assertOk();

        $sessions = collect($api->getJson("/api/v1/student/cohorts/{$this->cohort->id}/sessions")->assertOk()->json('sessions'));
        $this->assertSame([$this->recordings['jan']->id], $sessions->pluck('recording_id')->filter()->values()->all());

        $recent = collect($api->getJson('/api/v1/student/dashboard')->assertOk()->json('data.recent_recordings')
            ?? $api->getJson('/api/v1/student/dashboard')->json('recent_recordings'));
        $this->assertNotContains('Recording nov', $recent->pluck('title')->all());
        $this->assertContains('Recording jan', $recent->pluck('title')->all());
    }

    public function test_the_subscription_day_itself_is_included(): void
    {
        $this->joinOn('2026-12-20 21:00');
        Carbon::setTestNow('2027-01-20 09:00');

        $titles = collect($this->actingAs($this->student, 'sanctum')
            ->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library")->json('recordings'))->pluck('title')->sort()->values();

        $this->assertSame(['Recording dec', 'Recording jan'], $titles->all());
    }

    public function test_upgrading_from_live_only_starts_the_library_on_the_upgrade_day(): void
    {
        $member = $this->joinOn('2026-11-01 09:00', library: false);
        $this->assertNull($member->library_access_since);

        Carbon::setTestNow('2026-12-15 09:00');
        $member->update(['library_access' => true]);
        $this->assertSame('2026-12-15', $member->fresh()->library_access_since->toDateString());

        $member = $member->fresh();
        $this->assertFalse($member->canWatchRecording($this->recordings['nov']->load('session')));
        $this->assertTrue($member->canWatchRecording($this->recordings['dec']->load('session')));
    }

    public function test_the_teacher_still_sees_every_recording(): void
    {
        $this->joinOn('2027-01-10 09:00');

        $this->actingAs($this->teacher, 'sanctum')
            ->getJson("/api/v1/student/recordings/{$this->recordings['nov']->id}/stream")
            ->assertOk();
    }
}
