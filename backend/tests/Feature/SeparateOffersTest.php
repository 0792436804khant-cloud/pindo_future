<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\Enrollment;
use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\PlatformSettings;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Cohorts\CohortInvitationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** Live sessions, library, both, one extra session, a course: each is sold alone, at its own price. */
class SeparateOffersTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $reviewer;

    private User $teacher;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        Storage::fake('public');
        $this->reviewer = $this->superAdmin();
        $this->teacher = $this->makeUser('teacher');
        config(['streaming.livekit.api_key' => 'test-key', 'streaming.livekit.api_secret' => str_repeat('x', 40), 'streaming.livekit.url' => 'wss://live.test']);
    }

    private const ALL_THREE = [
        'sells_live' => true, 'live_sessions_price' => 2500, 'sells_library' => true, 'library_price' => 1500,
        'sells_bundle' => true, 'bundle_price' => 3500,
    ];

    private function cohort(array $offers = self::ALL_THREE, array $extra = []): StudyCohort
    {
        return StudyCohort::create($offers + $extra + [
            'teacher_id' => $this->teacher->id, 'name' => 'فوج', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true,
            'included_sessions_count' => 8, 'max_students' => 50,
        ])->refresh();
    }

    private function post_receipt(User $student, string $url, array $extra = [])
    {
        return $this->actingAs($student, 'sanctum')->post("/api/v1/student/{$url}", $extra + [
            'receipt' => UploadedFile::fake()->createWithContent('r.pdf', '%PDF-1.4 ' . uniqid('', true)),
            'payment_method' => 'CCP',
        ], ['Accept' => 'application/json']);
    }

    private function sent(User $student, string $url, array $extra = []): Order
    {
        return Order::findOrFail($this->post_receipt($student, $url, $extra)->assertCreated()->json('data.order_id'));
    }

    private function approve(Order $order): Order
    {
        return app(ReceiptReviewService::class)->approve($order, $this->reviewer)['order'];
    }

    private function extraSession(StudyCohort $cohort, array $extra = []): ClassroomSession
    {
        return ClassroomSession::create($extra + ['user_id' => $cohort->teacher_id, 'cohort_id' => $cohort->id, 'title' => 'مراجعة', 'status' => 'active',
            'started_at' => now(), 'scheduled_at' => now(), 'session_category' => 'extra_paid', 'extra_price_dzd' => 600]);
    }

    private function subscriber(StudyCohort $cohort): User
    {
        $student = $this->makeUser('student');
        $this->approve($this->sent($student, "cohorts/{$cohort->id}/subscribe-receipt", ['package_type' => 'full_bundle']));

        return $student;
    }

    private function sold(StudyCohort $cohort): array
    {
        return collect($cohort->offers())->pluck('price_dzd', 'package_type')->all();
    }

    /* ---------------------------------------------------------------- offers and prices */

    public function test_the_teacher_sells_the_library_only(): void
    {
        $id = $this->actingAs($this->teacher, 'sanctum')->postJson('/api/v1/teacher/cohorts', [
            'name' => 'مكتبة', 'subject' => 'رياضيات', 'academic_level' => '3AS',
            'sells_live' => false, 'sells_library' => true, 'library_price' => 1000, 'sells_bundle' => false,
        ])->assertCreated()->json('data.id');
        $cohort = StudyCohort::find($id);
        $student = $this->makeUser('student');

        $this->assertEquals(['library_only' => 1000], $this->sold($cohort));
        $this->assertEquals(1000, $cohort->monthly_price);   // what older apps show
        foreach (['live_only', 'full_bundle'] as $package) {
            $this->post_receipt($student, "cohorts/{$id}/subscribe-receipt", ['package_type' => $package])->assertUnprocessable();
        }
        $order = $this->sent($student, "cohorts/{$id}/subscribe-receipt");   // no package named: the only one there is
        $this->assertSame('library_only', $order->package_type);
        $this->approve($order);
        $this->assertEquals(100, TeacherEarning::sole()->platform_fee);
        $this->assertFalse(CohortMember::sole()->live_access);
    }

    public function test_offers_that_make_no_sense_are_refused(): void
    {
        $form = ['name' => 'ف', 'subject' => 'رياضيات', 'academic_level' => '3AS'];
        $wrong = [
            ['sells_live' => false, 'sells_library' => false, 'sells_bundle' => false],
            ['bundle_price' => 2000] + self::ALL_THREE,
            ['bundle_price' => 4500] + self::ALL_THREE,
        ];
        foreach ($wrong as $offers) {
            $this->actingAs($this->teacher, 'sanctum')->postJson('/api/v1/teacher/cohorts', $form + $offers)
                ->assertUnprocessable()->assertJsonValidationErrors('offers');
        }
        $this->assertSame(0, StudyCohort::count());
    }

    public function test_the_teacher_changes_the_offers_of_an_open_cohort(): void
    {
        $cohort = $this->cohort();
        $url = "/api/v1/teacher/cohorts/{$cohort->id}";
        $this->actingAs($this->teacher, 'sanctum');

        $this->putJson($url, ['sells_live' => true, 'live_sessions_price' => 3000, 'sells_library' => false, 'sells_bundle' => false])->assertOk();
        $this->assertEquals(['live_only' => 3000], $this->sold($cohort->refresh()));
        $this->assertFalse($cohort->include_library);

        $this->putJson($url, ['sells_live' => false])->assertUnprocessable();
        $this->assertEquals(['live_only' => 3000], $this->sold($cohort->refresh()));
        $this->getJson('/api/v1/teacher/cohorts')->assertOk()->assertJsonPath('data.0.offers.0.price_dzd', 3000)
            ->assertJsonMissingPath('data.0.previous_offers');
    }

    public function test_older_apps_that_send_one_price_still_change_what_students_pay(): void
    {
        $single = $this->cohort(['monthly_price' => 2000]);
        $single->update(['monthly_price' => 2600]);
        $this->assertEquals(2600, $single->refresh()->priceOf('live_only'));
        $this->assertEquals(2600, $single->priceOf('full_bundle'));

        $three = $this->cohort();
        $three->update(['library_price' => 0]);
        $this->assertFalse($three->refresh()->sells_library);
        $this->assertTrue($three->sells_live);
        $three->update(['name' => 'اسم جديد']);
        $this->assertEquals(['live_only' => 2500, 'full_bundle' => 3500], $this->sold($three->refresh()));
    }

    public function test_the_school_sets_the_price_of_each_offer_and_receives_the_money(): void
    {
        $owner = $this->makeUser(Role::INSTITUTION);
        $school = Institution::create(['owner_id' => $owner->id, 'type' => Institution::TYPE_LANGUAGE_SCHOOL, 'name' => 'Lingua',
            'status' => Institution::STATUS_APPROVED, 'id_document_path' => 'institution_ids/1/card.jpg']);
        InstitutionMember::create(['institution_id' => $school->id, 'user_id' => $this->teacher->id, 'role' => 'teacher', 'status' => 'active', 'joined_at' => now()]);
        $cohort = $this->cohort(self::ALL_THREE, ['institution_id' => $school->id, 'track' => 'languages', 'language' => 'en', 'cefr_level' => 'B1']);

        $this->actingAs($owner, 'sanctum')->patchJson("/api/v1/institution/cohorts/{$cohort->id}", [
            'sells_live' => true, 'live_sessions_price' => 4000, 'sells_library' => true, 'library_price' => 2000, 'sells_bundle' => true, 'bundle_price' => 5000,
            'extra_sessions_is_paid' => true, 'extra_session_price_dzd' => 700,
        ])->assertOk()->assertJsonPath('data.offers.0.price_dzd', 4000)->assertJsonPath('data.extra_session_price_dzd', 700);
        $this->actingAs($this->teacher, 'sanctum')->putJson("/api/v1/teacher/cohorts/{$cohort->id}", ['sells_live' => false])->assertForbidden();

        $order = $this->sent($this->makeUser('student'), "cohorts/{$cohort->id}/subscribe-receipt", ['package_type' => 'live_only']);
        $this->approve($order);
        $this->assertSame([$owner->id, $school->id], [TeacherEarning::sole()->teacher_id, TeacherEarning::sole()->institution_id]);
        $this->assertEquals(3400, TeacherEarning::sole()->net_amount);
    }

    public function test_the_price_the_student_saw_stays_valid_for_three_days(): void
    {
        $cohort = $this->cohort();
        $url = "cohorts/{$cohort->id}/subscribe-receipt";
        $cohort->update(['sells_live' => true, 'live_sessions_price' => 3000, 'bundle_price' => 4200]);

        $old = $this->sent($this->makeUser('student'), $url, ['package_type' => 'full_bundle', 'shown_price' => 3500]);
        $this->assertEquals(3500, $old->amount);
        $this->approve($old);
        $this->assertEquals(3500, TeacherEarning::sole()->gross_amount);

        $invented = $this->sent($this->makeUser('student'), $url, ['package_type' => 'full_bundle', 'shown_price' => 100]);
        $this->assertEquals([4200, 100], [$invented->amount, $invented->payment_metadata['shown_price']]);

        $this->travel(73)->hours();
        $late = $this->sent($this->makeUser('student'), $url, ['package_type' => 'full_bundle', 'shown_price' => 3500]);
        $this->assertEquals(4200, $late->amount);
    }

    public function test_commission_and_recipient_are_fixed_when_the_receipt_is_sent(): void
    {
        $cohort = $this->cohort();
        $course = $this->course();
        $orders = [
            $this->sent($this->makeUser('student'), "cohorts/{$cohort->id}/subscribe-receipt", ['package_type' => 'live_only']),
            $this->sent($this->makeUser('student'), "courses/{$course->id}/receipt"),
        ];
        app(PlatformSettings::class)->set('commission.live_rate', 0.5, $this->reviewer);
        app(PlatformSettings::class)->set('commission.course_rate', 0.5, $this->reviewer);
        foreach ($orders as $order) {
            $this->approve($order);
            $snapshot = $order->pricing_snapshot;
            $earning = TeacherEarning::where('order_id', $order->id)->sole();
            $this->assertEquals($snapshot['platform_fee'], $earning->platform_fee);
            $this->assertSame($this->teacher->id, $earning->teacher_id);
            $this->assertLessThan($order->amount / 2, (float) $earning->platform_fee);
        }
    }

    /* ---------------------------------------------------------------- free offers */

    public function test_a_free_offer_is_joined_directly_and_again_when_it_ends(): void
    {
        $cohort = $this->cohort(['sells_live' => true, 'live_sessions_price' => 0, 'sells_library' => true, 'library_price' => 800, 'sells_bundle' => false]);
        $student = $this->makeUser('student');
        $join = fn (string $package) => $this->actingAs($student, 'sanctum')->postJson("/api/v1/student/cohorts/{$cohort->id}/join", ['package_type' => $package]);

        $join('library_only')->assertStatus(402);
        $this->post_receipt($student, "cohorts/{$cohort->id}/subscribe-receipt", ['package_type' => 'live_only'])->assertUnprocessable();
        $join('live_only')->assertSuccessful();
        $join('live_only')->assertUnprocessable();
        $this->assertFalse(CohortMember::sole()->library_access);

        $this->travel(31)->days();
        $join('live_only')->assertSuccessful();
        $this->assertTrue(CohortMember::sole()->ends_at->isFuture());
        $this->assertGreaterThanOrEqual(8, CohortMember::sole()->remainingSessions());
        $this->assertSame(0, TeacherEarning::count());
    }

    public function test_older_apps_join_a_free_cohort_without_library(): void
    {
        $cohort = $this->cohort(['sells_live' => true, 'live_sessions_price' => 0]);
        $this->actingAs($this->makeUser('student'), 'sanctum')->postJson("/api/v1/student/cohorts/{$cohort->id}/join", ['package_type' => 'full_bundle'])->assertSuccessful();
        $this->assertSame([true, false], [CohortMember::sole()->live_access, CohortMember::sole()->library_access]);
    }

    public function test_an_invited_student_enters_with_what_is_free_only(): void
    {
        $free = ['sells_live' => true, 'live_sessions_price' => 0, 'sells_library' => true, 'library_price' => 800, 'sells_bundle' => false];
        $member = app(CohortInvitationService::class)->add($this->cohort($free), $this->makeUser('student'))->refresh();
        $this->assertSame([true, false], [$member->live_access, $member->library_access]);
        $member = app(CohortInvitationService::class)->add($this->cohort(), $this->makeUser('student'))->refresh();
        $this->assertSame([false, false], [$member->live_access, $member->library_access]);
    }

    /* ---------------------------------------------------------------- one extra session */

    public function test_an_extra_session_is_paid_and_opened_alone(): void
    {
        $cohort = $this->cohort();
        [$payer, $other] = [$this->subscriber($cohort), $this->subscriber($cohort)];
        $session = $this->extraSession($cohort);
        $token = fn (User $u) => $this->actingAs($u, 'sanctum')->postJson("/api/v1/sessions/{$session->session_id}/token");
        $before = CohortMember::where('student_id', $payer->id)->sole()->only(['sessions_quota', 'sessions_attended', 'ends_at']);

        $token($payer)->assertForbidden()->assertJsonPath('requires_extra_payment', true)->assertJsonPath('receipt_pending', false);
        $order = $this->sent($payer, "sessions/{$session->session_id}/receipt");
        $this->assertSame([600.0, 'extra_session', $session->id], [(float) $order->amount, $order->package_type, $order->classroom_session_id]);
        $this->post_receipt($payer, "sessions/{$session->session_id}/receipt")->assertUnprocessable()->assertJsonPath('receipt_pending', true);
        $token($payer)->assertForbidden()->assertJsonPath('receipt_pending', true);

        $this->approve($order);
        $token($payer)->assertOk();
        $token($other)->assertForbidden();
        $this->actingAs($other, 'sanctum')->postJson("/api/v1/sessions/{$session->session_id}/attendance/join")->assertForbidden();
        $this->post_receipt($payer, "sessions/{$session->session_id}/receipt")->assertUnprocessable();

        $this->assertEquals($before, CohortMember::where('student_id', $payer->id)->sole()->only(['sessions_quota', 'sessions_attended', 'ends_at']));
        $this->assertEquals([90, 510], [TeacherEarning::where('order_id', $order->id)->value('platform_fee'), TeacherEarning::where('order_id', $order->id)->value('net_amount')]);
    }

    public function test_extra_sessions_are_for_members_and_refusing_one_keeps_the_subscription(): void
    {
        $cohort = $this->cohort();
        $session = $this->extraSession($cohort, ['status' => 'scheduled', 'started_at' => null, 'scheduled_at' => now()->addDay()]);
        $this->post_receipt($this->makeUser('student'), "sessions/{$session->session_id}/receipt")->assertUnprocessable();

        $student = $this->subscriber($cohort);
        $order = $this->sent($student, "sessions/{$session->session_id}/receipt");
        // A renewal can be sent while the extra session's receipt is still waiting.
        $this->sent($student, "cohorts/{$cohort->id}/subscribe-receipt", ['package_type' => 'live_only']);
        app(ReceiptReviewService::class)->reject($order, 'الصورة غير واضحة', $this->reviewer);
        $this->assertSame('active', CohortMember::where('student_id', $student->id)->sole()->status);

        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/dashboard')->assertOk();
        $regular = $this->extraSession($cohort, ['session_category' => 'regular', 'extra_price_dzd' => 0]);
        $this->post_receipt($student, "sessions/{$regular->session_id}/receipt")->assertUnprocessable();
    }

    public function test_a_receipt_for_a_session_already_over_is_not_approved_and_a_paid_session_is_not_deleted(): void
    {
        $cohort = $this->cohort();
        $student = $this->subscriber($cohort);
        $session = $this->extraSession($cohort);
        $order = $this->sent($student, "sessions/{$session->session_id}/receipt");
        $this->actingAs($this->teacher, 'sanctum')->deleteJson("/api/v1/teacher/sessions/{$session->session_id}")->assertUnprocessable();
        $session->end();

        try {
            $this->approve($order);
            $this->fail('An ended session should not be sold.');
        } catch (AdminActionException $e) {
            $this->assertStringContainsString('انتهت', $e->getMessage());
        }
        $this->assertSame('pending', $order->fresh()->status);
        $this->post_receipt($this->subscriber($cohort), "sessions/{$session->session_id}/receipt")->assertUnprocessable();
    }

    /* ---------------------------------------------------------------- courses */

    private function course(array $extra = []): Course
    {
        return Course::create($extra + ['teacher_id' => $this->teacher->id, 'title' => 'دورة الدوال', 'slug' => uniqid('c'), 'price' => 2000, 'status' => 'published', 'is_published' => true]);
    }

    public function test_a_course_is_paid_by_receipt(): void
    {
        $course = $this->course();
        $student = $this->makeUser('student');
        $order = $this->sent($student, "courses/{$course->id}/receipt");
        $this->assertSame('course', $order->package_type);
        $this->assertSame(0, Enrollment::count());

        $this->approve($order);
        $this->assertTrue(Enrollment::where('user_id', $student->id)->active()->exists());
        $this->assertEquals(2000, TeacherEarning::sole()->gross_amount);
        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/orders')->assertJsonFragment(['title' => 'دورة الدوال', 'product_name' => 'دورة']);
        $this->post_receipt($student, 'courses/' . $this->course(['price' => 0])->id . '/receipt')->assertUnprocessable();
    }

    public function test_only_students_send_receipts(): void
    {
        $this->post_receipt($this->makeUser('parent'), 'courses/' . $this->course()->id . '/receipt')->assertForbidden();
        $this->post_receipt($this->teacher, "cohorts/{$this->cohort()->id}/subscribe-receipt")->assertForbidden();
    }
}
