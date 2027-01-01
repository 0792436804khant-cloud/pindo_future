<?php

namespace Tests\Feature;

use App\Jobs\SendPushNotificationJob;
use App\Models\AppNotification;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortAttendanceRecord;
use App\Models\CohortAttendanceSession;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Models\WebPushSubscription;
use App\Services\Cohorts\SessionQuotaService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Queue;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** A student is told in time, and once, that a paid subscription must be renewed. */
class RenewalNoticeTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $student;
    private User $teacher;
    private StudyCohort $cohort;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->travelTo(now('Africa/Algiers')->setTime(10, 0)->utc());
        $this->student = $this->makeUser('student');
        $this->teacher = $this->makeUser('teacher');
        $this->cohort = $this->cohort('فوج الرياضيات');
    }

    private function cohort(string $name, int $price = 2500): StudyCohort
    {
        return StudyCohort::create([
            'teacher_id' => $this->teacher->id, 'name' => $name, 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'monthly_price' => $price, 'live_sessions_price' => $price, 'library_price' => 0, 'bundle_price' => $price,
            'include_library' => true, 'included_sessions_count' => 8, 'max_students' => 50,
        ]);
    }

    private function member(array $extra = [], ?StudyCohort $cohort = null): CohortMember
    {
        return CohortMember::create($extra + [
            'cohort_id' => ($cohort ?? $this->cohort)->id, 'student_id' => $this->student->id, 'status' => 'active', 'live_access' => true,
            'library_access' => true, 'sessions_quota' => 8, 'sessions_attended' => 0, 'joined_at' => now(), 'ends_at' => now()->addDays(20),
        ]);
    }

    private function attend(): void
    {
        $class = ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'حصة', 'status' => 'active',
            'started_at' => now(), 'scheduled_at' => now(), 'session_category' => 'regular']);
        $quota = app(SessionQuotaService::class);
        $this->assertTrue($quota->enter($class, $this->student));
        $this->assertTrue($quota->enter($class, $this->student)); // back after a cut: not counted, not told again
    }

    private function pass(): void
    {
        $this->artisan('pindo:expire-subscriptions')->assertSuccessful();
    }

    /** @return list<string> */
    private function told(): array
    {
        return AppNotification::where('user_id', $this->student->id)->where('type', 'like', 'subscription_%')->orderBy('id')->pluck('type')->all();
    }

    public function test_classes_running_out_are_told_before_during_and_after_the_last_one(): void
    {
        Queue::fake();
        WebPushSubscription::create(['user_id' => $this->student->id, 'endpoint' => 'https://push.test/1', 'endpoint_hash' => str_repeat('a', 64), 'p256dh' => 'x', 'auth' => 'y']);
        $member = $this->member(['sessions_quota' => 3]);
        $this->attend();
        $this->assertSame([], $this->told());
        $this->attend();
        $this->assertSame(['subscription_sessions_low'], $this->told());
        $this->attend();
        $this->assertSame(['subscription_sessions_low', 'subscription_quota_reached'], $this->told());

        $this->pass(); // the last class is still running
        $this->assertCount(2, $this->told());
        $this->travel(4)->hours();
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_sessions_low', 'subscription_quota_reached', 'subscription_sessions_used'], $this->told());

        $last = AppNotification::latest('id')->first();
        $this->assertStringContainsString('فوج الرياضيات', $last->body);
        $this->assertStringContainsString('3/3', $last->body);
        $this->assertSame(['renew', $member->cohort_id, $this->teacher->teacher_id],
            [$last->data['action'], $last->data['cohort_id'], $last->data['teacher_id']]);
        $this->assertSame('sessions', $last->toApiArray()['channel']);
        Queue::assertPushed(SendPushNotificationJob::class, 3);

        // Renewed, then used up again: told again.
        $member->refresh()->update(['sessions_quota' => 4, 'ends_at' => now()->addDays(40)]);
        $this->pass();
        $this->assertCount(3, $this->told());
        $member->update(['sessions_attended' => 4]);
        $this->pass();
        $this->assertCount(4, $this->told());
    }

    public function test_the_end_is_told_three_days_before_and_when_it_comes_by_day_only(): void
    {
        $member = $this->member(['ends_at' => now()->addDays(4)]);
        $this->pass();
        $this->assertSame([], $this->told());

        $this->travel(36)->hours(); // 22:00
        $this->pass();
        $this->assertSame([], $this->told());
        $this->travel(11)->hours(); // 09:00
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_ending'], $this->told());

        $this->travelTo($member->ends_at->copy()->subHours(20)); // the last day
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_ending', 'subscription_ending'], $this->told());

        $this->travelTo($member->ends_at->copy()->addHours(13)); // 23:00 of the last day
        $this->pass();
        $this->assertSame('suspended', $member->fresh()->status);
        $this->assertCount(2, $this->told());
        $this->travel(10)->hours();
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_ending', 'subscription_ending', 'subscription_ended'], $this->told());
    }

    public function test_someone_whose_subscription_ended_before_the_notices_existed_is_told_once(): void
    {
        $this->member(['status' => 'suspended', 'ends_at' => now()->subDays(3)]);
        $this->member(['status' => 'suspended', 'ends_at' => now()->subDays(50)], $this->cohort('فوج قديم'));
        $this->member(['status' => 'cancelled', 'ends_at' => now()->subDays(3)], $this->cohort('فوج مسترجع'));
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_ended'], $this->told());
    }

    public function test_an_ended_subscription_shows_its_renewal_and_no_complaint(): void
    {
        $member = $this->member(['ends_at' => now()->addDays(20)]);
        $order = fn (string $status) => Order::create(['user_id' => $this->student->id, 'cohort_id' => $this->cohort->id, 'order_number' => 'ORD_'.$status,
            'amount' => 2500, 'currency' => 'DZD', 'status' => $status, 'package_type' => 'full_bundle', 'payment_method' => 'CCP']);
        $order('completed');
        $this->actingAs($this->student, 'sanctum');
        $this->getJson('/api/v1/student/orders')->assertJsonPath('data.0.subscription_over', false)
            ->assertJsonPath('data.0.complaint_reasons.0.key', 'not_activated');
        $this->getJson('/api/v1/student/dashboard')->assertJsonCount(1, 'data.enrolled_cohorts')->assertJsonCount(0, 'data.ended_cohorts');

        $this->travel(21)->days();
        $this->pass();
        $this->getJson('/api/v1/student/orders')->assertJsonPath('data.0.subscription_over', true)->assertJsonPath('data.0.complaint_reasons', []);
        $this->getJson('/api/v1/student/dashboard')->assertJsonCount(0, 'data.enrolled_cohorts')
            ->assertJsonPath('data.ended_cohorts.0.cohort_id', $this->cohort->id)
            ->assertJsonPath('data.ended_cohorts.0.ends_at', $member->ends_at->toDateString())
            ->assertJsonPath('data.ended_cohorts.0.receipt_pending', false)
            ->assertJsonPath('data.ended_cohorts.0.renewal.bundle_price', 2500);

        $order('pending');
        \Illuminate\Support\Facades\Cache::flush();
        $this->getJson('/api/v1/student/dashboard')->assertJsonPath('data.ended_cohorts.0.receipt_pending', true);

        // A closed cohort cannot be renewed.
        $this->cohort->update(['is_active' => false]);
        \Illuminate\Support\Facades\Cache::flush();
        $this->getJson('/api/v1/student/dashboard')->assertJsonCount(0, 'data.ended_cohorts');
    }

    public function test_someone_who_paid_is_not_asked_to_pay(): void
    {
        $member = $this->member(['ends_at' => now()->addDays(2)]);
        $order = Order::create(['user_id' => $this->student->id, 'cohort_id' => $this->cohort->id, 'package_type' => 'full_bundle',
            'amount' => 2500, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'CCP']);
        $this->pass();
        $this->assertSame([], $this->told());

        $order->update(['status' => 'failed']); // refused: now they must know
        $this->pass();
        $this->assertSame(['subscription_ending'], $this->told());

        $member->update(['ends_at' => now()->addDays(32)]);
        $this->travel(3)->days();
        $this->pass();
        $this->assertCount(1, $this->told());
        $this->assertSame('active', $member->fresh()->status);
    }

    public function test_free_and_closed_cohorts_ask_for_nothing(): void
    {
        $this->member(['ends_at' => now()->addDay(), 'sessions_quota' => 0], $this->cohort('مجاني', 0));
        $closed = $this->cohort('مغلق');
        $this->member(['ends_at' => now()->addDay()], $closed);
        $closed->update(['is_active' => false]);
        $this->pass();
        $this->travel(2)->days();
        $this->pass();
        $this->assertSame([], $this->told());
        $this->assertSame(2, CohortMember::where('status', 'suspended')->count());
    }

    public function test_a_library_that_ends_alone_is_told(): void
    {
        $member = $this->member(['library_ends_at' => now()->addHour()]);
        $this->travel(2)->hours();
        $this->pass();
        $this->pass();
        $this->assertSame(['subscription_library_ended'], $this->told());
        $this->assertSame('active', $member->fresh()->status);
    }

    public function test_the_list_of_classes_shows_the_real_presence_and_the_local_time(): void
    {
        $this->member();
        $class = fn (string $title, string $at) => ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id,
            'title' => $title, 'status' => 'ended', 'scheduled_at' => $at]);
        $entered = $class('دخلها', now()->subDays(3)->setTime(23, 30));
        $missed = $class('غاب عنها', now()->subDays(2)->setTime(17, 0));
        $class('بلا مناداة', now()->subDay()->setTime(17, 0));
        ClassroomAttendance::create(['session_id' => $entered->session_id, 'user_id' => $this->student->id, 'role' => 'student', 'joined_at' => now()]);
        $roll = CohortAttendanceSession::create(['cohort_id' => $this->cohort->id, 'classroom_session_id' => $missed->id, 'month_key' => '2027-01',
            'label' => 'ح1', 'session_date' => $missed->scheduled_at]);
        CohortAttendanceRecord::create(['attendance_session_id' => $roll->id, 'student_id' => $this->student->id, 'status' => 'A']);

        $rows = collect($this->actingAs($this->student, 'sanctum')->getJson("/api/v1/student/cohorts/{$this->cohort->id}/sessions")
            ->assertOk()->json('sessions'))->keyBy('title');
        $this->assertSame(['حاضر', 'غائب', 'منتهية'], [$rows['دخلها']['status'], $rows['غاب عنها']['status'], $rows['بلا مناداة']['status']]);
        $this->assertSame('18:00', $rows['غاب عنها']['time']); // 17:00 UTC
        $this->assertSame([now()->subDays(2)->toDateString(), '00:30'], [$rows['دخلها']['date'], $rows['دخلها']['time']]);
    }

    public function test_the_student_library_shows_every_cohort_even_beside_a_busy_one(): void
    {
        $quiet = $this->cohort('فوج هادئ');
        $this->member();
        $this->member([], $quiet);
        foreach ([[$quiet, 1], [$this->cohort, 70]] as [$cohort, $count]) {
            for ($i = 1; $i <= $count; $i++) {
                $this->travel(1)->minutes();
                $class = ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $cohort->id, 'title' => "حصة {$i}", 'status' => 'ended', 'scheduled_at' => now()]);
                SessionRecording::create(['classroom_session_id' => $class->id, 'cohort_id' => $cohort->id, 'teacher_id' => $this->teacher->id,
                    'title' => "تسجيل {$i}", 'video_storage_path' => "recordings/{$cohort->id}-{$i}.mp4", 'is_published' => true]);
            }
        }
        $this->actingAs($this->student, 'sanctum');
        $recent = collect($this->getJson('/api/v1/student/dashboard')->assertOk()->json('data.recent_recordings'));
        $this->assertSame(1, $recent->where('cohort_id', $quiet->id)->count());
        $this->assertSame(20, $recent->where('cohort_id', $this->cohort->id)->count());
        $this->assertSame('تسجيل 70', $recent->first()['title']);
        $this->assertTrue($recent->every(fn ($r) => $r['is_accessible']));
        $this->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library")->assertOk()->assertJsonPath('recordings_count', 70);
    }
}
