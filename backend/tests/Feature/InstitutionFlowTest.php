<?php

namespace Tests\Feature;

use App\Models\AdminAuditLog;
use App\Models\AppNotification;
use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Institutions\InstitutionService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/** Languages & Academies, phases 2–5: registration, review, teachers, cohorts, money, students. */
class InstitutionFlowTest extends TestCase
{
    use RefreshDatabase;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        $this->admin = $this->user('admin@example.com', Role::ADMIN);
    }

    private function user(string $email, string $role, array $extra = []): User
    {
        return User::create(['name' => explode('@', $email)[0], 'email' => $email, 'password' => 'Password123!', 'role' => $role] + $extra);
    }

    private function as(User $user): static
    {
        $this->app['auth']->forgetGuards();
        $this->flushHeaders();

        return $this->withHeader('Authorization', 'Bearer ' . $user->createToken('t')->plainTextToken);
    }

    private function register(array $data = []): TestResponse
    {
        $this->app['auth']->forgetGuards();
        $this->flushHeaders();

        return $this->postJson('/api/v1/auth/register', $data + [
            'name' => 'Owner', 'email' => 'school@example.com', 'phone' => '0550123456',
            'password' => 'Password123!', 'password_confirmation' => 'Password123!',
            'role' => Role::INSTITUTION, 'institution_type' => Institution::TYPE_LANGUAGE_SCHOOL,
            'institution_name' => 'Lingua Constantine', 'wilaya' => 25,
        ]);
    }

    /** An approved language school with one active teacher. */
    private function approvedSchool(): array
    {
        $owner = $this->user('owner@example.com', Role::INSTITUTION);
        $school = Institution::create([
            'owner_id' => $owner->id, 'type' => Institution::TYPE_LANGUAGE_SCHOOL, 'name' => 'Lingua',
            'status' => Institution::STATUS_APPROVED, 'id_document_path' => 'institution_ids/1/card.jpg',
        ]);
        $teacher = $this->user('teacher@example.com', Role::TEACHER, ['teacher_id' => 'TCH_ONE']);
        InstitutionMember::create(['institution_id' => $school->id, 'user_id' => $teacher->id, 'role' => 'teacher', 'status' => 'active', 'joined_at' => now()]);

        return [$owner, $school, $teacher];
    }

    private function schoolCohort(Institution $school, User $teacher, array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + [
            'teacher_id' => $teacher->id, 'institution_id' => $school->id, 'name' => 'English B1', 'subject' => 'English',
            'academic_level' => 'B1', 'track' => 'languages', 'language' => 'en', 'cefr_level' => 'B1',
            'is_active' => true, 'monthly_price' => 3000, 'live_sessions_price' => 3000, 'included_sessions_count' => 8,
        ]);
    }

    /* ------------------------------------------------------------ phase 2: registration and review */

    public function test_an_institution_registers_and_waits_for_review(): void
    {
        $response = $this->register()->assertCreated()
            ->assertJsonPath('user.role', Role::INSTITUTION)
            ->assertJsonPath('user.institution.status', Institution::STATUS_PENDING)
            ->assertJsonPath('user.institution.track', 'languages')
            ->assertJsonPath('user.institution.has_id_document', false);

        $owner = User::where('email', 'school@example.com')->first();
        $this->assertSame('Lingua Constantine', $owner->ownedInstitution->name);
        $this->assertSame(25, $owner->ownedInstitution->wilaya);
        $this->assertNotEmpty($response->json('token'));
    }

    public function test_registration_needs_the_institution_type_and_name(): void
    {
        $this->register(['institution_type' => null, 'institution_name' => null])
            ->assertStatus(422)
            ->assertJsonValidationErrors(['institution_type', 'institution_name']);
        $this->register(['institution_type' => 'university'])->assertStatus(422)->assertJsonValidationErrors('institution_type');
        $this->assertSame(0, Institution::count());
        $this->assertNull(User::where('email', 'school@example.com')->first());
    }

    public function test_other_roles_register_exactly_as_before(): void
    {
        $this->register(['role' => Role::STUDENT, 'email' => 'kid@example.com'])->assertCreated()->assertJsonPath('user.institution', null);
        $this->assertSame(0, Institution::count());
    }

    public function test_the_owner_sends_the_id_card_and_only_signed_links_open_it(): void
    {
        $this->register();
        $owner = User::where('email', 'school@example.com')->first();

        $this->as($owner)->post('/api/v1/institution/id-document', ['document' => UploadedFile::fake()->create('card.exe', 10)], ['Accept' => 'application/json'])
            ->assertStatus(422)->assertJsonValidationErrors('document');

        $response = $this->as($owner)->post('/api/v1/institution/id-document', ['document' => UploadedFile::fake()->image('card.jpg')], ['Accept' => 'application/json'])
            ->assertOk()
            ->assertJsonPath('data.has_id_document', true)
            ->assertJsonPath('data.status', Institution::STATUS_PENDING);

        $path = $owner->ownedInstitution->fresh()->id_document_path;
        $this->assertStringStartsWith(InstitutionService::ID_DOCUMENT_DIR . '/', $path);
        Storage::disk('public')->assertExists($path);
        $this->assertTrue(AppNotification::where('user_id', $this->admin->id)->where('type', 'institution_review_requested')->exists());

        $this->app['auth']->forgetGuards();
        $this->flushHeaders();
        $this->get($response->json('data.id_document_url'))->assertOk();
        $this->get('/api/v1/media/institution-documents/' . $owner->ownedInstitution->id)->assertForbidden();
    }

    public function test_only_institution_accounts_reach_the_institution_api(): void
    {
        [, , $teacher] = $this->approvedSchool();
        $this->as($teacher)->getJson('/api/v1/institution')->assertForbidden();
        $this->app['auth']->forgetGuards();
        $this->flushHeaders();
        $this->getJson('/api/v1/institution')->assertUnauthorized();
    }

    public function test_the_administration_approves_rejects_and_suspends(): void
    {
        $this->register();
        $owner = User::where('email', 'school@example.com')->first();
        $id = $owner->ownedInstitution->id;

        // No ID card yet.
        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/approve")->assertStatus(422);

        $this->as($owner)->post('/api/v1/institution/id-document', ['document' => UploadedFile::fake()->image('card.jpg')], ['Accept' => 'application/json'])->assertOk();
        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/reject", ['reason' => ''])->assertStatus(422);
        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/reject", ['reason' => 'البطاقة غير واضحة'])
            ->assertOk()->assertJsonPath('data.status', Institution::STATUS_REJECTED);

        // A new card puts it back in the queue.
        $this->as($owner)->post('/api/v1/institution/id-document', ['document' => UploadedFile::fake()->image('card2.jpg')], ['Accept' => 'application/json'])
            ->assertOk()->assertJsonPath('data.status', Institution::STATUS_PENDING);

        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/approve")->assertOk()->assertJsonPath('data.status', Institution::STATUS_APPROVED);
        $this->as($owner)->post('/api/v1/institution/id-document', ['document' => UploadedFile::fake()->image('card3.jpg')], ['Accept' => 'application/json'])
            ->assertStatus(422);

        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/suspend", ['reason' => 'شكاوى متكررة'])->assertOk()->assertJsonPath('data.status', Institution::STATUS_SUSPENDED);
        $this->as($owner)->patchJson('/api/v1/institution', ['name' => 'New'])->assertForbidden();
        $this->as($this->admin)->postJson("/api/v1/admin/institutions/{$id}/reinstate")->assertOk()->assertJsonPath('data.status', Institution::STATUS_APPROVED);

        foreach (['institution.rejected', 'institution.approved', 'institution.suspended', 'institution.reinstated'] as $action) {
            $this->assertTrue(AdminAuditLog::where('action', $action)->exists(), $action);
        }
        $this->assertSame(4, AppNotification::where('user_id', $owner->id)->where('type', 'like', 'institution.%')->count());
    }

    public function test_reviewing_needs_the_permission(): void
    {
        [$owner, $school] = $this->approvedSchool();
        $this->as($owner)->getJson('/api/v1/admin/institutions')->assertForbidden();
        $this->as($this->admin)->getJson('/api/v1/admin/institutions?status=approved')->assertOk()->assertJsonPath('data.0.id', $school->id);
    }

    /* ------------------------------------------------------------ phase 3: teachers */

    public function test_a_pending_institution_cannot_invite(): void
    {
        $this->register();
        $owner = User::where('email', 'school@example.com')->first();
        $this->user('t@example.com', Role::TEACHER);

        $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 't@example.com'])->assertForbidden();
    }

    public function test_invitation_round_trip(): void
    {
        [$owner, $school] = $this->approvedSchool();
        $newTeacher = $this->user('new@example.com', Role::TEACHER, ['teacher_id' => 'TCH_NEW']);
        $this->user('kid@example.com', Role::STUDENT);

        $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 'kid@example.com'])->assertNotFound();
        $invite = $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 'TCH_NEW'])
            ->assertCreated()->assertJsonPath('data.status', 'invited');
        $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 'NEW@example.com'])->assertStatus(422);
        $this->assertTrue(AppNotification::where('user_id', $newTeacher->id)->where('type', 'institution_invitation')->exists());

        $membershipId = $invite->json('data.id');
        $this->as($newTeacher)->getJson('/api/v1/teacher/institutions')
            ->assertOk()->assertJsonPath('data.0.status', 'invited')->assertJsonPath('data.0.institution.name', 'Lingua');

        // Someone else's invitation is invisible.
        $otherTeacher = $this->user('other@example.com', Role::TEACHER);
        $this->as($otherTeacher)->postJson("/api/v1/teacher/institutions/{$membershipId}/accept")->assertNotFound();

        $this->as($newTeacher)->postJson("/api/v1/teacher/institutions/{$membershipId}/accept")->assertOk()->assertJsonPath('data.0.status', 'active');
        $this->as($newTeacher)->postJson("/api/v1/teacher/institutions/{$membershipId}/accept")->assertStatus(422);
        $this->assertTrue(AppNotification::where('user_id', $owner->id)->where('type', 'institution_member_joined')->exists());

        $this->as($owner)->getJson('/api/v1/institution/members')->assertOk()->assertJsonCount(2, 'data');
        $this->assertSame(2, $school->teachers()->count());
    }

    public function test_a_declined_invitation_can_be_sent_again(): void
    {
        [$owner] = $this->approvedSchool();
        $teacher = $this->user('new@example.com', Role::TEACHER);

        $id = $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 'new@example.com'])->json('data.id');
        $this->as($teacher)->postJson("/api/v1/teacher/institutions/{$id}/decline")->assertOk()->assertJsonCount(0, 'data');
        $this->as($owner)->postJson('/api/v1/institution/members', ['identifier' => 'new@example.com'])->assertCreated()->assertJsonPath('data.id', $id);
    }

    public function test_managers_manage_teachers_but_not_managers_or_money(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $manager = $this->user('manager@example.com', Role::TEACHER);
        $member = InstitutionMember::create(['institution_id' => $school->id, 'user_id' => $manager->id, 'role' => 'manager', 'status' => 'active']);

        // The owner names managers; the manager account is a teacher account and uses the teacher API.
        $teacherMember = InstitutionMember::where('user_id', $teacher->id)->first();
        $this->as($owner)->patchJson("/api/v1/institution/members/{$teacherMember->id}", ['role' => 'manager'])->assertOk()->assertJsonPath('data.role', 'manager');
        $this->as($owner)->patchJson("/api/v1/institution/members/{$teacherMember->id}", ['role' => 'teacher'])->assertOk();
        $this->as($manager)->patchJson("/api/v1/institution/members/{$member->id}", ['role' => 'teacher'])->assertForbidden();
    }

    public function test_a_teacher_with_active_institution_cohorts_cannot_leave_or_be_removed(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $member = InstitutionMember::where('user_id', $teacher->id)->first();

        $this->as($teacher)->postJson("/api/v1/teacher/institutions/{$member->id}/leave")->assertStatus(422);
        $this->as($owner)->deleteJson("/api/v1/institution/members/{$member->id}")->assertStatus(422);

        $this->as($owner)->patchJson("/api/v1/institution/cohorts/{$cohort->id}", ['is_active' => false])->assertOk();
        $this->as($owner)->deleteJson("/api/v1/institution/members/{$member->id}")->assertOk()->assertJsonPath('data.status', 'removed');
        $this->assertTrue(AppNotification::where('user_id', $teacher->id)->where('type', 'institution_membership_ended')->exists());
    }

    /* ------------------------------------------------------------ phase 4: cohorts and money */

    public function test_the_institution_opens_a_cohort_for_one_of_its_teachers(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $stranger = $this->user('stranger@example.com', Role::TEACHER);
        $form = ['name' => 'Français A2', 'subject' => 'Français', 'language' => 'fr', 'cefr_level' => 'A2', 'monthly_price' => 2500, 'track' => 'school'];

        $this->as($owner)->postJson('/api/v1/institution/cohorts', $form + ['teacher_id' => $stranger->id])->assertStatus(422);
        $this->as($owner)->postJson('/api/v1/institution/cohorts', ['teacher_id' => $teacher->id, 'name' => 'X', 'subject' => 'Fr', 'language' => 'fr'])
            ->assertStatus(422)->assertJsonValidationErrors('cefr_level');

        $response = $this->as($owner)->postJson('/api/v1/institution/cohorts', $form + ['teacher_id' => $teacher->id])
            ->assertCreated()
            ->assertJsonPath('data.track', 'languages')   // the school's track, whatever the form says
            ->assertJsonPath('data.language', 'fr')
            ->assertJsonPath('data.cefr_level', 'A2')
            ->assertJsonPath('data.teacher.id', $teacher->id);

        $cohort = StudyCohort::find($response->json('data.id'));
        $this->assertSame($school->id, $cohort->institution_id);
        $this->assertTrue(AppNotification::where('user_id', $teacher->id)->where('type', 'institution_cohort_assigned')->exists());

        // The teacher finds it with their cohorts, and teaches it, but the institution runs it.
        $this->as($teacher)->getJson('/api/v1/teacher/cohorts')->assertOk()->assertJsonFragment(['id' => $cohort->id]);
        $this->as($teacher)->putJson("/api/v1/teacher/cohorts/{$cohort->id}", ['monthly_price' => 1])->assertForbidden();
        $this->as($teacher)->putJson("/api/v1/teacher/cohorts/{$cohort->id}", ['description' => 'Bienvenue'])->assertOk();
        $this->as($teacher)->deleteJson("/api/v1/teacher/cohorts/{$cohort->id}")->assertForbidden();
    }

    public function test_another_institution_cannot_touch_the_cohort(): void
    {
        [, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $rival = $this->user('rival@example.com', Role::INSTITUTION);
        Institution::create(['owner_id' => $rival->id, 'type' => 'academy', 'name' => 'Rival', 'status' => 'approved']);

        $this->as($rival)->patchJson("/api/v1/institution/cohorts/{$cohort->id}", ['name' => 'Mine'])->assertNotFound();
        $this->as($rival)->getJson("/api/v1/institution/cohorts/{$cohort->id}/speaking-report")->assertNotFound();
    }

    public function test_an_independent_teacher_opens_a_language_cohort(): void
    {
        $teacher = $this->user('solo@example.com', Role::TEACHER);

        $this->as($teacher)->postJson('/api/v1/teacher/cohorts', [
            'name' => 'Deutsch A1', 'subject' => 'Deutsch', 'academic_level' => 'A1',
            'track' => 'languages', 'language' => 'de', 'cefr_level' => 'A1', 'monthly_price' => 2000,
        ])->assertCreated()->assertJsonPath('data.track', 'languages')->assertJsonPath('data.institution_id', null);

        $this->as($teacher)->postJson('/api/v1/teacher/cohorts', [
            'name' => 'Maths', 'subject' => 'Maths', 'academic_level' => '3AS',
        ])->assertCreated()->assertJsonPath('data.track', 'school');
    }

    public function test_the_money_of_an_institution_cohort_goes_to_the_institution(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $own = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'Own', 'subject' => 'Maths', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000, 'included_sessions_count' => 4]);
        $student = $this->user('kid@example.com', Role::STUDENT);
        $order = fn (StudyCohort $c, string $n) => Order::create([
            'order_number' => $n, 'user_id' => $student->id, 'cohort_id' => $c->id, 'package_type' => 'live',
            'amount' => $c->monthly_price, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob',
        ]);

        app(ReceiptReviewService::class)->approve($order($cohort, 'ORD-1'), $this->admin);
        app(ReceiptReviewService::class)->approve($order($own, 'ORD-2'), $this->admin);

        $institutionEarning = TeacherEarning::where('cohort_id', $cohort->id)->first();
        $this->assertSame($owner->id, $institutionEarning->teacher_id);
        $this->assertSame($school->id, $institutionEarning->institution_id);
        $this->assertEqualsWithDelta(3000 * 0.85, (float) $institutionEarning->net_amount, 0.01, 'commission unchanged: 15% live');
        $this->assertSame($teacher->id, TeacherEarning::where('cohort_id', $own->id)->value('teacher_id'));

        // The teacher hears about the student, without the amount; the owner gets the amount.
        $teacherNote = AppNotification::where('user_id', $teacher->id)->where('type', 'new_enrollment')->where('data->cohort_id', $cohort->id)->first();
        $this->assertStringNotContainsString('دج', $teacherNote->body);
        $this->assertTrue(AppNotification::where('user_id', $owner->id)->where('type', 'new_enrollment')->exists());

        $this->as($owner)->getJson('/api/v1/institution/earnings')->assertOk();
        $this->as($owner)->getJson('/api/v1/institution')->assertOk()->assertJsonPath('data.stats.net_earned', 2550);
        $this->as($teacher)->getJson('/api/v1/teacher/earnings')->assertOk();
        $this->assertEqualsWithDelta(2000 * 0.85, (float) TeacherEarning::where('teacher_id', $teacher->id)->sum('net_amount'), 0.01);
    }

    public function test_an_academy_lists_its_specialties_on_its_page(): void
    {
        [$owner, $school] = $this->approvedSchool();
        $school->update(['type' => Institution::TYPE_ACADEMY, 'slug' => 'pipou']);

        $this->as($owner)->patchJson('/api/v1/institution', [
            'specialties' => ['  AutoCAD ', 'المحاسبة', 'autocad', '', 'الطبخ   الاحترافي'],
        ])->assertOk();

        // Trimmed, blanks and repeats dropped, order kept.
        $this->assertSame(['AutoCAD', 'المحاسبة', 'الطبخ الاحترافي'], $school->fresh()->specialties);
        $this->getJson('/api/v1/institutions/pipou')->assertOk()
            ->assertJsonPath('data.specialties', ['AutoCAD', 'المحاسبة', 'الطبخ الاحترافي']);
        $this->getJson('/api/v1/institutions')->assertOk()->assertJsonPath('data.0.specialties.0', 'AutoCAD');

        $this->as($owner)->patchJson('/api/v1/institution', ['specialties' => array_fill(0, 21, 'Excel')])
            ->assertStatus(422);
        $this->as($owner)->patchJson('/api/v1/institution', ['specialties' => [str_repeat('x', 61)]])
            ->assertStatus(422);

        // Clearing the list leaves none.
        $this->as($owner)->patchJson('/api/v1/institution', ['specialties' => []])->assertOk();
        $this->assertNull($school->fresh()->specialties);
    }

    public function test_the_school_withdraws_to_its_bank_account(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $student = $this->user('kid@example.com', Role::STUDENT);
        app(ReceiptReviewService::class)->approve(Order::create([
            'order_number' => 'ORD-B', 'user_id' => $student->id, 'cohort_id' => $cohort->id, 'package_type' => 'live',
            'amount' => 3000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob',
        ]), $this->admin);

        // A bank withdrawal needs the bank's name and the RIB.
        $this->as($owner)->postJson('/api/v1/institution/payouts/request', [
            'amount' => 2000, 'payout_method' => 'bank_transfer', 'bank_name' => 'BNA', 'account_holder_name' => 'Lingua',
        ])->assertStatus(422);

        $this->as($owner)->postJson('/api/v1/institution/payouts/request', [
            'amount' => 2000, 'payout_method' => 'bank_transfer', 'bank_name' => 'BNA',
            'bank_account_rib' => '00100123456789012345', 'account_holder_name' => 'Lingua',
        ])->assertSuccessful();

        $this->assertDatabaseHas('teacher_payouts', [
            'teacher_id' => $owner->id, 'payout_method' => 'bank_transfer', 'bank_account_rib' => '00100123456789012345',
        ]);
        $this->as($owner)->getJson('/api/v1/institution/earnings')->assertOk()
            ->assertJsonPath('payout_accounts.bank_name', 'BNA')
            ->assertJsonPath('payout_accounts.preferred_method', 'bank_transfer');
    }

    public function test_the_teacher_sees_the_school_cohorts_income_apart_from_their_own(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $own = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'Own', 'subject' => 'Maths', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000, 'included_sessions_count' => 4]);
        $student = $this->user('kid@example.com', Role::STUDENT);
        foreach ([[$cohort, 'ORD-1'], [$own, 'ORD-2']] as [$c, $n]) {
            app(ReceiptReviewService::class)->approve(Order::create([
                'order_number' => $n, 'user_id' => $student->id, 'cohort_id' => $c->id, 'package_type' => 'live',
                'amount' => $c->monthly_price, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob',
            ]), $this->admin);
        }
        \Illuminate\Support\Facades\Cache::flush();

        $data = $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()->json('data');

        // The teacher's own earnings hold only their own cohort.
        $this->assertEqualsWithDelta(2000 * 0.85, (float) $data['stats']['total_earnings'], 0.01);
        // The school's cohort shows under the school, with the school's name on the cohort.
        $this->assertCount(1, $data['institution_income']);
        $this->assertSame('Lingua', $data['institution_income'][0]['institution_name']);
        $this->assertEqualsWithDelta(3000, (float) $data['institution_income'][0]['gross_amount'], 0.01);
        $schoolCohort = collect($data['cohorts'])->firstWhere('id', $cohort->id);
        $this->assertSame('Lingua', $schoolCohort['institution_name']);
        $this->assertNull(collect($data['cohorts'])->firstWhere('id', $own->id)['institution_name']);
    }

    public function test_the_school_follows_a_cohorts_students_sessions_and_money(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $student = $this->user('kid@example.com', Role::STUDENT);
        app(ReceiptReviewService::class)->approve(Order::create([
            'order_number' => 'ORD-9', 'user_id' => $student->id, 'cohort_id' => $cohort->id, 'package_type' => 'live',
            'amount' => 3000, 'currency' => 'DZD', 'status' => 'pending', 'payment_method' => 'baridimob',
        ]), $this->admin);
        $session = \App\Models\ClassroomSession::create([
            'user_id' => $teacher->id, 'cohort_id' => $cohort->id, 'title' => 'Lesson 1', 'status' => 'ended',
            'scheduled_at' => now()->subDay(), 'started_at' => now()->subDay(), 'ended_at' => now()->subDay()->addHour(),
        ]);
        \App\Models\ClassroomAttendance::create(['session_id' => $session->session_id, 'user_id' => $student->id, 'role' => 'student', 'joined_at' => now()->subDay()]);
        \App\Models\ClassroomAttendance::create(['session_id' => $session->session_id, 'user_id' => $teacher->id, 'role' => 'teacher', 'joined_at' => now()->subDay()]);

        $this->as($owner)->getJson("/api/v1/institution/cohorts/{$cohort->id}")->assertOk()
            ->assertJsonPath('data.teacher.name', $teacher->name)
            ->assertJsonCount(1, 'data.students')
            ->assertJsonPath('data.students.0.name', $student->name)
            ->assertJsonPath('data.sessions.0.title', 'Lesson 1')
            ->assertJsonPath('data.sessions.0.attended_students', 1)
            ->assertJsonPath('data.money.gross_amount', 3000);

        // Another school, a teacher and a student cannot read it.
        $rival = $this->user('rival@example.com', Role::INSTITUTION);
        Institution::create(['owner_id' => $rival->id, 'type' => 'academy', 'name' => 'Rival', 'status' => 'approved']);
        $this->as($rival)->getJson("/api/v1/institution/cohorts/{$cohort->id}")->assertNotFound();
        $this->as($teacher)->getJson("/api/v1/institution/cohorts/{$cohort->id}")->assertForbidden();
        $this->as($student)->getJson("/api/v1/institution/cohorts/{$cohort->id}")->assertForbidden();
    }

    public function test_a_suspended_institution_cannot_withdraw_and_its_cohorts_disappear(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);
        $student = $this->user('kid@example.com', Role::STUDENT);
        $school->update(['status' => Institution::STATUS_SUSPENDED]);

        $this->as($owner)->getJson('/api/v1/institution/earnings')->assertForbidden();
        $this->as($owner)->postJson('/api/v1/institution/payouts/request', ['amount' => 1000, 'ccp_account' => '123'])->assertForbidden();
        $this->as($student)->getJson('/api/v1/cohorts?track=languages')->assertOk()->assertJsonCount(0, 'data');
        $this->as($student)->postJson("/api/v1/student/cohorts/{$cohort->id}/join")->assertStatus(422);
    }

    /* ------------------------------------------------------------ students: two branches */

    public function test_students_see_each_branch_separately(): void
    {
        [, $school, $teacher] = $this->approvedSchool();
        $english = $this->schoolCohort($school, $teacher);
        $french = $this->schoolCohort($school, $teacher, ['name' => 'Fr', 'language' => 'fr', 'cefr_level' => 'A1']);
        $maths = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'Maths', 'subject' => 'Maths', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        $quran = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'Tajwid', 'subject' => 'Quran', 'academic_level' => 'all', 'is_active' => true, 'track' => 'academy', 'field' => 'quran', 'monthly_price' => 1500]);

        $ids = fn (string $query) => collect($this->getJson('/api/v1/cohorts' . $query)->assertOk()->json('data'))->pluck('id')->sort()->values()->all();

        $this->assertSame([$maths->id], $ids(''), 'the school branch (and older apps) are unchanged');
        $this->assertEqualsCanonicalizing([$english->id, $french->id], $ids('?track=languages'));
        $this->assertSame([$english->id], $ids('?track=languages&language=en&cefr_level=B1'));
        $this->assertSame([$quran->id], $ids('?track=academy&field=quran'));
        $this->assertCount(4, $ids("?teacher_id={$teacher->id}"));
        $this->getJson('/api/v1/cohorts?track=cooking')->assertStatus(422);

        $this->getJson('/api/v1/cohorts?track=languages')->assertJsonPath('data.0.institution.name', 'Lingua');
    }

    public function test_the_public_directory_lists_approved_institutions_only(): void
    {
        [, $school, $teacher] = $this->approvedSchool();
        $this->schoolCohort($school, $teacher);
        $pendingOwner = $this->user('p@example.com', Role::INSTITUTION);
        $pending = Institution::create(['owner_id' => $pendingOwner->id, 'type' => 'academy', 'name' => 'Pending Academy']);

        $this->getJson('/api/v1/institutions')->assertOk()->assertJsonCount(1, 'data')->assertJsonPath('data.0.active_cohorts', 1);
        $this->getJson("/api/v1/institutions/{$school->slug}")->assertOk()
            ->assertJsonPath('data.teachers.0.id', $teacher->id)
            ->assertJsonPath('data.cohorts.0.language_label', 'الإنجليزية')
            ->assertJsonMissingPath('data.id_document_path');
        $this->getJson("/api/v1/institutions/{$pending->slug}")->assertNotFound();
        $this->getJson('/api/v1/tracks')->assertOk()->assertJsonPath('data.cefr_levels.0.value', 'A1')->assertJsonPath('data.institution_types.1.value', 'academy');
    }

    public function test_teachers_can_be_filtered_by_branch(): void
    {
        [, $school, $teacher] = $this->approvedSchool();
        $this->schoolCohort($school, $teacher);
        $this->user('maths@example.com', Role::TEACHER);

        $this->getJson('/api/v1/teachers?track=languages&language=en')->assertOk()->assertJsonFragment(['name' => $teacher->name])->assertJsonMissing(['name' => 'maths']);
    }

    /* ------------------------------------------------------------ phase 5: speaking mode */

    public function test_the_institution_reads_its_cohorts_speaking_report_but_controls_no_microphone(): void
    {
        [$owner, $school, $teacher] = $this->approvedSchool();
        $cohort = $this->schoolCohort($school, $teacher);

        $this->as($owner)->getJson("/api/v1/institution/cohorts/{$cohort->id}/speaking-report")
            ->assertOk()->assertJsonPath('report.cohort_id', $cohort->id);
        // The microphone controls live under the teacher API, which an institution account never reaches.
        $this->as($owner)->getJson('/api/v1/teacher/sessions/ANY/speaking')->assertForbidden();
    }
}
