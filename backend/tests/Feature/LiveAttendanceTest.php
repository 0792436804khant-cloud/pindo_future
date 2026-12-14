<?php

namespace Tests\Feature;

use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\LiveEvent;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Tests\TestCase;

class LiveAttendanceTest extends TestCase
{
    use RefreshDatabase;

    private User $student;

    private ClassroomSession $session;

    private Carbon $start;

    private int $events = 0;

    protected function setUp(): void
    {
        parent::setUp();
        $teacher = User::create(['name' => 'T', 'email' => 't@example.com', 'password' => 'Password123!', 'role' => 'teacher']);
        $this->student = User::create(['name' => 'S', 'email' => 's@example.com', 'password' => 'Password123!', 'role' => 'student']);
        $this->start = Carbon::parse('2026-12-01 18:00:00');
        $this->session = ClassroomSession::create([
            'session_id' => 'SES_ATT', 'user_id' => $teacher->id, 'title' => 'حصة',
            'status' => ClassroomSession::STATUS_ACTIVE, 'scheduled_at' => $this->start, 'started_at' => $this->start,
        ]);
    }

    /** Delivers one webhook that happened `$minute` minutes after the start of the class. */
    private function event(string $type, int $minute, string $sid = 'PA_1', ?string $identity = null, ?int $joinedMinute = null): void
    {
        app(LiveOpsService::class)->recordEvent(array_filter([
            'id' => 'EV_' . ++$this->events,
            'event' => $type,
            'createdAt' => $this->start->copy()->addMinutes($minute)->timestamp,
            'room' => ['name' => 'SES_ATT', 'numParticipants' => 1],
            'participant' => $type === 'room_finished' ? null : array_filter([
                'identity' => $identity ?? "student_{$this->student->id}",
                'sid' => $sid,
                'joinedAt' => $joinedMinute === null ? null : $this->start->copy()->addMinutes($joinedMinute)->timestamp,
            ]),
        ]));
    }

    private function row(): ClassroomAttendance
    {
        return ClassroomAttendance::where('user_id', $this->student->id)->sole();
    }

    public function test_joining_and_leaving_records_the_time_in_class(): void
    {
        $this->event('participant_joined', 2);
        $this->assertNull($this->row()->left_at);
        $this->assertSame('student', $this->row()->role);

        $this->event('participant_left', 62);
        $this->assertSame(60 * 60, $this->row()->duration_seconds);
        $this->assertTrue($this->row()->joined_at->eq($this->start->copy()->addMinutes(2)));
    }

    public function test_a_reconnect_stays_one_row_without_the_gap(): void
    {
        $this->event('participant_joined', 0);
        $this->event('participant_left', 20);
        $this->event('participant_joined', 25, 'PA_2');
        $this->assertNull($this->row()->left_at, 'back in class');
        $this->event('participant_left', 40, 'PA_2');

        $this->assertSame(35 * 60, $this->row()->duration_seconds);
    }

    public function test_two_connections_at_once_and_late_events_count_once(): void
    {
        $this->event('participant_joined', 0);
        $this->event('participant_joined', 10, 'PA_2');
        // The old connection is closed after the new one is already open.
        $this->event('participant_left', 11);
        $this->assertNull($this->row()->left_at);
        $this->event('participant_left', 30, 'PA_2');

        $this->assertSame(30 * 60, $this->row()->duration_seconds);
    }

    public function test_a_lost_join_is_recovered_from_the_leave_event(): void
    {
        $this->event('participant_left', 30, joinedMinute: 5);

        $this->assertSame(25 * 60, $this->row()->duration_seconds);
    }

    public function test_the_end_of_the_class_closes_everyone_still_inside(): void
    {
        $this->event('participant_joined', 0);
        $this->event('room_finished', 90);

        $this->assertNotNull($this->row()->left_at);
        $this->assertSame(90 * 60, $this->row()->duration_seconds);
    }

    public function test_the_same_webhook_twice_and_unknown_people_change_nothing(): void
    {
        $this->event('participant_joined', 0);
        $this->events--;
        $this->event('participant_joined', 0);
        $this->event('participant_joined', 0, 'PA_9', 'student_999999');
        $this->event('participant_joined', 0, 'PA_8', 'user_5');

        $this->assertSame(1, ClassroomAttendance::count());
        $this->assertSame(3, LiveEvent::count());
    }
}
