<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortFreeAgreement;
use App\Models\CohortJoinRequest;
use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Cohorts\FreeCohortService;
use App\Services\Cohorts\SessionQuotaService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** Price 0: the administration agrees first, then students ask and the teacher or school answers. */
class FreeCohortTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $admin;

    private User $teacher;

    private FreeCohortService $free;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->admin = $this->superAdmin();
        $this->teacher = $this->makeUser('teacher', ['name' => 'أستاذ مجاني']);
        $this->free = app(FreeCohortService::class);
    }

    private const FREE = ['sells_live' => true, 'live_sessions_price' => 0, 'sells_library' => true, 'library_price' => 0, 'sells_bundle' => true, 'bundle_price' => 0];

    private function cohort(array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + self::FREE + [
            'teacher_id' => $this->teacher->id, 'name' => 'فوج مجاني', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'is_active' => true, 'max_students' => 30,
        ])->refresh();
    }

    private function openCohort(array $extra = []): StudyCohort
    {
        $cohort = $this->cohort($extra);
        $this->free->approve($cohort, $this->admin);

        return $cohort->refresh();
    }

    private function ask(User $student, StudyCohort $cohort, array $body = [])
    {
        return $this->actingAs($student, 'sanctum')->postJson("/api/v1/student/cohorts/{$cohort->id}/join", $body + ['by_request' => true]);
    }

    private function answer(User $by, string $answer, ?CohortJoinRequest $request = null, array $body = [])
    {
        $request ??= CohortJoinRequest::latest('id')->first();

        return $this->actingAs($by, 'sanctum')->postJson("/api/v1/cohort-join-requests/{$request->id}/{$answer}", $body);
    }

    private function member(User $student, StudyCohort $cohort): ?CohortMember
    {
        return CohortMember::where('cohort_id', $cohort->id)->where('student_id', $student->id)->first();
    }

    private function told(User $user, string $type): bool
    {
        return AppNotification::where('user_id', $user->id)->where('type', $type)->exists();
    }

    /** @return array{0: User, 1: Institution} */
    private function school(): array
    {
        Role::firstOrCreate(['name' => Role::INSTITUTION], ['label' => 'Institution']);
        $owner = $this->makeUser('institution');
        $school = Institution::create(['owner_id' => $owner->id, 'type' => 'academy', 'name' => 'أكاديمية النور', 'status' => Institution::STATUS_APPROVED, 'id_document_path' => 'x']);
        InstitutionMember::create(['institution_id' => $school->id, 'user_id' => $this->teacher->id, 'role' => 'teacher', 'status' => 'active']);

        return [$owner, $school];
    }

    /* ---------------------------------------------------------------- the agreement */

    public function test_a_cohort_made_free_waits_for_the_administration_and_is_hidden(): void
    {
        $response = $this->actingAs($this->teacher, 'sanctum')->postJson('/api/v1/teacher/cohorts', [
            'name' => 'دعم مجاني', 'subject' => 'رياضيات', 'academic_level' => '3AS', 'extra_sessions_is_paid' => true, 'extra_session_price_dzd' => 500,
        ] + self::FREE)->assertCreated()->assertJsonPath('data.free_review.status', 'pending');
        $this->assertStringContainsString('موافقتها', $response->json('message'));

        $cohort = StudyCohort::sole();
        $this->assertSame([CohortFreeAgreement::PENDING, false, 0.0], [$cohort->free_status, $cohort->extra_sessions_is_paid, $cohort->extra_session_price_dzd]);
        $agreement = CohortFreeAgreement::sole();
        $this->assertSame([$this->teacher->id, 'pending', ['live_only', 'library_only', 'full_bundle']], [$agreement->requested_by, $agreement->status, $agreement->packages]);
        $this->assertTrue($this->told($this->admin, 'cohort_free_review_requested'));

        $this->getJson('/api/v1/cohorts')->assertJsonCount(0, 'data');
        $this->getJson("/api/v1/cohorts?teacher_id={$this->teacher->id}")->assertJsonCount(0, 'data');
        $this->getJson("/api/v1/cohorts/{$cohort->id}/preview")->assertNotFound();
        $this->assertSame([], $this->getJson('/api/v1/search?q=' . rawurlencode('دعم مجاني'))->json('data'));
        $this->get("/teacher/{$this->teacher->teacher_id}")->assertOk()->assertDontSee('دعم مجاني');
        $this->ask($this->makeUser('student'), $cohort)->assertUnprocessable();
        $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/teacher/cohorts')->assertJsonPath('data.0.free_review.status', 'pending');
        $this->getJson('/api/v1/teacher/dashboard')->assertOk()->assertJsonFragment(['label' => 'ينتظر موافقة الإدارة']);
    }

    public function test_the_administration_opens_it_and_students_find_it(): void
    {
        $cohort = $this->openCohort();
        $this->assertTrue($this->told($this->teacher, 'cohort_free_approved'));
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'cohort.free_approved']);

        $this->getJson('/api/v1/cohorts')->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.offers.0.by_request', true)
            ->assertJsonMissingPath('data.0.free_status');
        $this->getJson("/api/v1/cohorts/{$cohort->id}/preview")->assertOk()->assertJsonMissing(['free_status' => 'approved']);
        $this->assertSame(['فوج مجاني'], collect($this->getJson('/api/v1/search?q=' . rawurlencode('فوج مجاني'))->json('data'))->pluck('name')->all());
        $this->get("/teacher/{$this->teacher->teacher_id}")->assertOk()->assertSee('فوج مجاني');

        // An ordinary change does not ask the administration again.
        $cohort->update(['name' => 'اسم جديد']);
        $this->assertSame('approved', $cohort->fresh()->free_status);
    }

    public function test_terms_open_the_cohort_only_after_its_owner_accepts_them(): void
    {
        $cohort = $this->cohort();
        $this->free->proposeTerms($cohort, ['terms' => 'حصتان في الأسبوع', 'max_students' => 1, 'until' => today()->addDays(10)->toDateString()], $this->admin);
        $this->assertTrue($this->told($this->teacher, 'cohort_free_terms'));
        $this->getJson('/api/v1/cohorts')->assertJsonCount(0, 'data');

        $url = "/api/v1/cohorts/{$cohort->id}/free-review";
        $this->actingAs($this->makeUser('teacher'), 'sanctum')->postJson("{$url}/accept-terms")->assertForbidden();
        $this->actingAs($this->teacher, 'sanctum')->postJson("{$url}/accept-terms")->assertOk()->assertJsonPath('data.status', 'approved')->assertJsonPath('data.max_students', 1);
        $this->postJson("{$url}/accept-terms")->assertUnprocessable();
        $agreement = CohortFreeAgreement::sole();
        $this->assertSame([$this->admin->id, $this->teacher->id], [$agreement->reviewed_by, $agreement->accepted_by]);

        // The agreed number of students and the agreed end are kept.
        [$one, $two] = [$this->makeUser('student'), $this->makeUser('student')];
        $this->ask($one, $cohort)->assertStatus(202);
        $this->ask($two, $cohort)->assertStatus(202);
        [$first, $second] = CohortJoinRequest::orderBy('id')->get()->all();
        $this->answer($this->teacher, 'accept', $first)->assertOk();
        $this->answer($this->teacher, 'accept', $second)->assertUnprocessable();
        $this->actingAs($this->teacher, 'sanctum')->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $two->student_id])->assertUnprocessable();
        $this->assertTrue($this->member($one, $cohort)->ends_at->isSameDay(today()->addDays(10)));

        $this->travel(11)->days();
        $this->artisan('pindo:expire-subscriptions');
        $this->getJson('/api/v1/cohorts')->assertJsonCount(0, 'data');
        $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/teacher/cohorts')->assertJsonPath('data.0.free_review.status', 'ended');

        // Asked again and approved without an end: the same student is back inside.
        $this->postJson($url, ['note' => 'نكمل شهراً آخر'])->assertOk()->assertJsonPath('data.status', 'pending');
        $this->free->approve($cohort, $this->admin);
        $member = $this->member($one, $cohort);
        $this->assertSame(['active', null], [$member->status, $member->ends_at]);
        $this->assertSame(['closed', 'approved'], CohortFreeAgreement::orderBy('id')->pluck('status')->all());
    }

    public function test_a_refused_cohort_can_be_explained_and_sent_again(): void
    {
        $cohort = $this->cohort();
        $this->free->reject($cohort, 'الوصف غير واضح', $this->admin);
        $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/teacher/cohorts')
            ->assertJsonPath('data.0.free_review.status', 'rejected')->assertJsonPath('data.0.free_review.review_note', 'الوصف غير واضح');
        $this->postJson("/api/v1/cohorts/{$cohort->id}/free-review", ['note' => 'دعم للمقبلين على البكالوريا'])->assertOk();
        $this->postJson("/api/v1/cohorts/{$cohort->id}/free-review")->assertOk();
        $this->assertSame('دعم للمقبلين على البكالوريا', CohortFreeAgreement::where('status', 'pending')->sole()->owner_note);
        $this->free->approve($cohort, $this->admin);
        $this->postJson("/api/v1/cohorts/{$cohort->id}/free-review")->assertUnprocessable();

        // The administration can stop an open one: students stay, nobody new enters.
        $student = $this->makeUser('student');
        $this->ask($student, $cohort);
        $this->answer($this->teacher, 'accept')->assertOk();
        $this->free->reject($cohort, 'شكاوى من الأولياء', $this->admin);
        $this->assertSame('active', $this->member($student, $cohort)->status);
        $this->ask($this->makeUser('student'), $cohort)->assertUnprocessable();
    }

    public function test_terms_need_something_and_a_future_date(): void
    {
        $cohort = $this->cohort();
        foreach ([[], ['terms' => '  '], ['until' => today()->toDateString()]] as $terms) {
            try {
                $this->free->proposeTerms($cohort, $terms, $this->admin);
                $this->fail('accepted ' . json_encode($terms));
            } catch (AdminActionException) {
                $this->assertSame('pending', $cohort->fresh()->free_status);
            }
        }
    }

    public function test_only_the_free_offer_of_a_mixed_cohort_waits(): void
    {
        $cohort = $this->cohort(['live_sessions_price' => 2000, 'sells_bundle' => false]);
        $this->assertSame('pending', $cohort->free_status);
        $listed = $this->getJson('/api/v1/cohorts')->assertJsonCount(1, 'data')->assertJsonCount(1, 'data.0.offers')->json('data.0');
        $this->assertSame([true, false, false], [$listed['sells_live'], $listed['sells_library'], $listed['include_library']]);
        $this->assertTrue($cohort->fresh()->sells_library, 'showing it never changes it');

        $this->free->approve($cohort, $this->admin);
        $this->getJson('/api/v1/cohorts')->assertJsonCount(2, 'data.0.offers');
    }

    public function test_making_more_things_free_asks_again_and_a_price_ends_it(): void
    {
        $cohort = $this->cohort(['live_sessions_price' => 2000, 'sells_bundle' => false]);
        $this->free->approve($cohort, $this->admin);
        $this->actingAs($this->teacher, 'sanctum')->putJson("/api/v1/teacher/cohorts/{$cohort->id}", self::FREE)->assertOk();
        $this->assertSame('pending', $cohort->fresh()->free_status);
        $this->free->approve($cohort, $this->admin);

        [$inside, $waiting] = [$this->makeUser('student'), $this->makeUser('student')];
        $this->ask($inside, $cohort)->assertStatus(202);
        $this->answer($this->teacher, 'accept')->assertOk();
        $this->ask($waiting, $cohort)->assertStatus(202);

        $this->actingAs($this->teacher, 'sanctum')->putJson("/api/v1/teacher/cohorts/{$cohort->id}", ['sells_live' => true, 'live_sessions_price' => 1500, 'sells_library' => false, 'sells_bundle' => false])->assertOk();
        $this->assertNull($cohort->fresh()->free_status);
        $this->assertSame('rejected', CohortJoinRequest::latest('id')->value('status'));
        $member = $this->member($inside, $cohort);
        $this->assertTrue($member->ends_at->isFuture() && $member->sessions_quota > 0, 'a last month, then an offer');
        $this->assertTrue($this->told($inside, 'cohort_no_longer_free') && $this->told($waiting, 'cohort_join_rejected'));
        $this->assertSame(0, CohortFreeAgreement::current()->count());
        $this->getJson('/api/v1/cohorts')->assertJsonCount(1, 'data');
    }

    /* ---------------------------------------------------------------- the requests */

    public function test_a_student_asks_the_teacher_reads_who_it_is_and_accepts(): void
    {
        $cohort = $this->openCohort();
        $student = $this->makeUser('student', ['name' => 'أمينة', 'wilaya' => 25, 'academic_level' => '3AS', 'phone' => '0550001122']);
        $this->ask($student, $cohort, ['message' => 'أدرس في ثانوية الحرية'])->assertStatus(202)->assertJsonPath('request.status', 'pending');
        $this->ask($student, $cohort)->assertStatus(202);
        $this->assertSame(1, CohortJoinRequest::count(), 'pressed twice is one request');
        $this->assertNull($this->member($student, $cohort));
        $this->assertSame(1, AppNotification::where('user_id', $this->teacher->id)->where('type', 'cohort_join_requested')->count());

        $list = $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/cohort-join-requests')->assertOk()
            ->assertJsonPath('data.0.student.name', 'أمينة')->assertJsonPath('data.0.student.wilaya', 25)
            ->assertJsonPath('data.0.message', 'أدرس في ثانوية الحرية')->assertJsonPath('data.0.free_places', 30);
        $this->assertStringNotContainsString('0550001122', $list->getContent());
        $this->assertStringNotContainsString($student->email, $list->getContent());
        $this->getJson('/api/v1/teacher/cohorts')->assertJsonPath('data.0.waiting_requests', 1);

        $this->answer($this->teacher, 'accept')->assertOk();
        $this->answer($this->teacher, 'accept')->assertUnprocessable();
        $this->answer($this->teacher, 'reject')->assertUnprocessable();
        $member = $this->member($student, $cohort);
        $this->assertSame(['active', true, true, 0, null], [$member->status, $member->live_access, $member->library_access, $member->sessions_quota, $member->ends_at]);
        $this->assertSame(1, $cohort->fresh()->enrolled_count);
        $this->assertTrue($this->told($student, 'cohort_join_accepted'));
        $this->assertSame(0, TeacherEarning::count());

        $this->ask($student, $cohort)->assertUnprocessable();
        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/join-requests')->assertJsonPath('data.0.status', 'accepted');
        $this->getJson('/api/v1/student/dashboard')->assertOk()
            ->assertJsonPath('data.enrolled_cohorts.0.is_free', true)
            ->assertJsonPath('data.enrolled_cohorts.0.unlimited_sessions', true)
            ->assertJsonPath('data.enrolled_cohorts.0.has_remaining_sessions', true)
            ->assertJsonPath('data.enrolled_cohorts.0.renewal', null);
    }

    public function test_classes_of_a_free_cohort_are_never_used_up(): void
    {
        $cohort = $this->openCohort(['included_sessions_count' => 1]);
        $student = $this->makeUser('student');
        $this->ask($student, $cohort);
        $this->answer($this->teacher, 'accept');
        foreach (range(1, 12) as $n) {
            $session = ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $cohort->id, 'title' => "حصة {$n}", 'status' => 'active', 'session_number' => $n]);
            $this->assertTrue(app(SessionQuotaService::class)->enter($session, $student));
        }
        $this->assertSame(12, $this->member($student, $cohort)->sessions_attended);
        $this->assertFalse($this->told($student, 'subscription_quota_reached'));
        $this->actingAs($this->teacher, 'sanctum')->getJson("/api/v1/teacher/cohorts/{$cohort->id}/attendance")->assertOk()->assertJsonPath('data.students.0.sessions_attended', 12)
            ->assertJsonPath('data.students.0.sessions_quota', 13)->assertJsonPath('data.students.0.unlimited_sessions', true);
        $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", ['title' => 'x', 'session_category' => 'extra_paid', 'extra_price_dzd' => 500])->assertUnprocessable();
        $this->postJson("/api/v1/teacher/cohorts/{$cohort->id}/sessions", ['title' => 'x', 'session_category' => 'extra_free'])->assertCreated();
    }

    public function test_a_refusal_carries_its_reason_and_a_new_request_waits_a_day(): void
    {
        $cohort = $this->openCohort();
        $student = $this->makeUser('student');
        $this->ask($student, $cohort);
        $this->answer($this->teacher, 'reject', body: ['reason' => str_repeat('ا', 301)])->assertUnprocessable();
        $this->answer($this->teacher, 'reject', body: ['reason' => 'الفوج للسنة الثالثة فقط'])->assertOk();
        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/join-requests')->assertJsonPath('data.0.reason', 'الفوج للسنة الثالثة فقط');
        $this->ask($student, $cohort)->assertUnprocessable();
        $this->travel(25)->hours();
        $this->ask($student, $cohort)->assertStatus(202);

        $this->actingAs($student, 'sanctum')->deleteJson("/api/v1/student/cohorts/{$cohort->id}/join-request")->assertOk();
        $this->deleteJson("/api/v1/student/cohorts/{$cohort->id}/join-request")->assertNotFound();
        $this->answer($this->teacher, 'accept')->assertUnprocessable();
        $this->assertNull($this->member($student, $cohort));
    }

    public function test_asking_and_withdrawing_in_a_loop_stops(): void
    {
        $cohort = $this->openCohort();
        $student = $this->makeUser('student');
        foreach (range(1, 3) as $_) {
            $this->ask($student, $cohort)->assertStatus(202);
            $this->deleteJson("/api/v1/student/cohorts/{$cohort->id}/join-request")->assertOk();
        }
        $this->ask($student, $cohort)->assertUnprocessable();
    }

    public function test_nobody_else_sees_or_answers_requests(): void
    {
        $cohort = $this->openCohort();
        $student = $this->makeUser('student');
        $this->ask($student, $cohort);
        foreach ([$this->makeUser('teacher'), $this->makeUser('student'), $student, $this->makeUser('parent')] as $other) {
            $this->actingAs($other, 'sanctum')->getJson('/api/v1/cohort-join-requests')->assertOk()->assertJsonCount(0, 'data');
            $this->answer($other, 'accept')->assertForbidden();
            $this->answer($other, 'reject')->assertForbidden();
            $this->postJson("/api/v1/cohorts/{$cohort->id}/free-review")->assertForbidden();
        }
        $this->ask($this->teacher, $cohort)->assertForbidden();
        $this->assertSame('pending', CohortJoinRequest::sole()->status);
    }

    public function test_an_academy_runs_its_free_cohort(): void
    {
        [$owner, $school] = $this->school();
        $created = $this->actingAs($owner, 'sanctum')->postJson('/api/v1/institution/cohorts', [
            'teacher_id' => $this->teacher->id, 'name' => 'برمجة مجانية', 'subject' => 'برمجة', 'academic_level' => 'مبتدئ', 'field' => 'programming',
        ] + self::FREE)->assertCreated()->assertJsonPath('data.free_review.status', 'pending');
        $cohort = StudyCohort::findOrFail($created->json('data.id'));
        $this->getJson("/api/v1/institutions/{$school->slug}")->assertOk()->assertJsonCount(0, 'data.cohorts');
        $this->getJson('/api/v1/institutions')->assertJsonPath('data.0.active_cohorts', 0);

        $this->free->proposeTerms($cohort, ['terms' => 'بدون إشهار'], $this->admin);
        // Prices belong to the academy, so its teacher does not sign for it.
        $this->actingAs($this->teacher, 'sanctum')->postJson("/api/v1/cohorts/{$cohort->id}/free-review/accept-terms")->assertForbidden();
        $this->actingAs($owner, 'sanctum')->postJson("/api/v1/cohorts/{$cohort->id}/free-review/accept-terms")->assertOk();
        $page = $this->getJson("/api/v1/institutions/{$school->slug}")->assertJsonCount(1, 'data.cohorts');
        $this->assertArrayNotHasKey('free_review', $page->json('data.cohorts.0'));

        [$one, $two] = [$this->makeUser('student'), $this->makeUser('student')];
        $this->ask($one, $cohort)->assertStatus(202);
        $this->answer($owner, 'accept')->assertOk();
        $this->ask($two, $cohort)->assertStatus(202);
        $this->assertTrue($this->told($owner, 'cohort_join_requested') && $this->told($this->teacher, 'cohort_join_requested'));
        $this->actingAs($owner, 'sanctum')->getJson('/api/v1/institution/cohorts')->assertJsonPath('data.0.waiting_requests', 1);
        $this->getJson("/api/v1/institution/cohorts/{$cohort->id}")->assertOk()->assertJsonPath('data.free_review.terms', 'بدون إشهار');
        $this->answer($this->teacher, 'accept')->assertOk();

        // A suspended academy answers nobody, and nobody asks.
        $school->update(['status' => Institution::STATUS_SUSPENDED]);
        $this->ask($this->makeUser('student'), $cohort)->assertUnprocessable();
        $this->actingAs($owner, 'sanctum')->getJson('/api/v1/cohort-join-requests')->assertJsonCount(0, 'data');
    }

    public function test_the_teacher_adding_a_student_answers_the_open_request(): void
    {
        $student = $this->makeUser('student');
        $waiting = $this->cohort(['name' => 'ينتظر']);
        $this->actingAs($this->teacher, 'sanctum')->postJson("/api/v1/teacher/cohorts/{$waiting->id}/members", ['student_identifier' => $student->student_id])->assertUnprocessable();

        $cohort = $this->openCohort();
        $this->ask($student, $cohort);
        $this->actingAs($this->teacher, 'sanctum')->postJson("/api/v1/teacher/cohorts/{$cohort->id}/members", ['student_identifier' => $student->student_id])->assertCreated();
        $this->assertSame('accepted', CohortJoinRequest::sole()->status);
        $this->assertSame(0, $this->member($student, $cohort)->sessions_quota);
    }

    public function test_a_free_library_never_shortens_or_extends_paid_classes(): void
    {
        $cohort = $this->cohort(['live_sessions_price' => 2000, 'sells_bundle' => false]);
        $this->free->approve($cohort, $this->admin);
        $student = $this->makeUser('student');
        $ends = now()->addDays(12)->startOfSecond();
        CohortMember::create(['cohort_id' => $cohort->id, 'student_id' => $student->id, 'status' => 'active', 'package_type' => 'live_only', 'price_paid_dzd' => 2000,
            'live_access' => true, 'library_access' => false, 'sessions_quota' => 8, 'sessions_attended' => 3, 'joined_at' => now(), 'ends_at' => $ends]);
        $this->ask($student, $cohort, ['package_type' => 'library_only'])->assertStatus(202);
        $this->answer($this->teacher, 'accept')->assertOk();
        $member = $this->member($student, $cohort);
        $this->assertSame([8, 3, true, true, 2000.0], [$member->sessions_quota, $member->sessions_attended, $member->live_access, $member->library_access, $member->price_paid_dzd]);
        $this->assertTrue($member->ends_at->equalTo($ends));
        $this->ask($student, $cohort, ['package_type' => 'live_only'])->assertStatus(402);
    }

    public function test_older_apps_are_told_that_a_request_was_sent(): void
    {
        $cohort = $this->openCohort(['sells_library' => false, 'sells_bundle' => false]);
        $response = $this->actingAs($this->makeUser('student'), 'sanctum')->postJson("/api/v1/student/cohorts/{$cohort->id}/join", ['package_type' => 'full_bundle'])->assertStatus(409);
        $this->assertStringContainsString('أرسلنا طلبك', $response->json('message'));
        $this->assertSame('live_only', CohortJoinRequest::sole()->package_type);
    }
}
