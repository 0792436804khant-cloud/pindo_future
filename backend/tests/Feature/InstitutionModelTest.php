<?php

namespace Tests\Feature;

use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Support\InstitutionAccess;
use App\Support\TeachingTracks;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Gate;
use Illuminate\Support\Facades\Validator;
use Tests\TestCase;

/** Languages & Academies, phase 1: data model, roles and permissions. */
class InstitutionModelTest extends TestCase
{
    use RefreshDatabase;

    private User $owner;

    private Institution $school;

    protected function setUp(): void
    {
        parent::setUp();
        $this->owner = $this->user('owner@example.com', Role::INSTITUTION);
        $this->school = Institution::create([
            'owner_id' => $this->owner->id,
            'type' => Institution::TYPE_LANGUAGE_SCHOOL,
            'name' => 'Oxford Constantine',
            'id_document_path' => 'institutions/1/id-card.jpg',
            'status' => Institution::STATUS_APPROVED,
        ]);
    }

    private function user(string $email, string $role): User
    {
        return User::create(['name' => $email, 'email' => $email, 'password' => 'Password123!', 'role' => $role]);
    }

    private function member(User $teacher, string $role = InstitutionMember::ROLE_TEACHER, string $status = InstitutionMember::STATUS_ACTIVE, ?Institution $institution = null): InstitutionMember
    {
        return InstitutionMember::create([
            'institution_id' => ($institution ?? $this->school)->id,
            'user_id' => $teacher->id,
            'role' => $role,
            'status' => $status,
            'joined_at' => now(),
        ]);
    }

    private function cohort(User $teacher, array $extra = []): StudyCohort
    {
        return StudyCohort::create([
            'teacher_id' => $teacher->id, 'name' => 'C', 'subject' => 'English', 'academic_level' => 'adults',
            'is_active' => true, 'monthly_price' => 3000,
        ] + $extra);
    }

    public function test_existing_cohorts_stay_school_support_and_belong_to_their_teacher(): void
    {
        $teacher = $this->user('t@example.com', Role::TEACHER);
        $cohort = $this->cohort($teacher)->refresh();

        $this->assertSame(TeachingTracks::SCHOOL, $cohort->track);
        $this->assertNull($cohort->institution_id);
        $this->assertFalse($cohort->belongsToInstitution());
    }

    public function test_an_institution_gets_a_unique_slug_and_its_track(): void
    {
        $other = $this->user('owner2@example.com', Role::INSTITUTION);
        $second = Institution::create(['owner_id' => $other->id, 'type' => Institution::TYPE_ACADEMY, 'name' => 'Oxford Constantine']);

        $this->assertSame('oxford-constantine', $this->school->slug);
        $this->assertSame('oxford-constantine-2', $second->slug);
        $this->assertSame(Institution::STATUS_PENDING, $second->refresh()->status);
        $this->assertSame(TeachingTracks::LANGUAGES, $this->school->track());
        $this->assertSame(TeachingTracks::ACADEMY, $second->track());
        $this->assertSame($this->school->id, $this->owner->ownedInstitution->id);
    }

    public function test_the_owners_id_card_never_appears_in_json(): void
    {
        $this->assertArrayNotHasKey('id_document_path', $this->school->toArray());
    }

    public function test_a_teacher_can_work_with_several_institutions_and_keep_their_own_cohorts(): void
    {
        $teacher = $this->user('t@example.com', Role::TEACHER);
        $academyOwner = $this->user('a@example.com', Role::INSTITUTION);
        $academy = Institution::create(['owner_id' => $academyOwner->id, 'type' => Institution::TYPE_ACADEMY, 'name' => 'Code Academy', 'status' => Institution::STATUS_APPROVED]);
        $this->member($teacher);
        $this->member($teacher, institution: $academy);
        $own = $this->cohort($teacher);
        $schoolCohort = $this->cohort($teacher, ['track' => TeachingTracks::LANGUAGES, 'institution_id' => $this->school->id, 'language' => 'en', 'cefr_level' => 'B1']);

        $this->assertEqualsCanonicalizing([$this->school->id, $academy->id], $teacher->institutions()->pluck('institutions.id')->all());
        $this->assertCount(2, $teacher->cohorts);
        $this->assertTrue($schoolCohort->belongsToInstitution());
        $this->assertFalse($own->belongsToInstitution());
        $this->assertSame([$schoolCohort->id], $this->school->cohorts()->pluck('id')->all());
    }

    public function test_only_active_members_count_as_teachers(): void
    {
        $active = $this->user('a1@example.com', Role::TEACHER);
        $invited = $this->user('a2@example.com', Role::TEACHER);
        $left = $this->user('a3@example.com', Role::TEACHER);
        $this->member($active);
        $this->member($invited, status: InstitutionMember::STATUS_INVITED);
        $this->member($left, status: InstitutionMember::STATUS_LEFT);

        $this->assertSame([$active->id], $this->school->teachers()->pluck('users.id')->all());
        $this->assertFalse(InstitutionAccess::isActiveMember($invited, $this->school));
    }

    public function test_who_may_do_what_in_an_approved_institution(): void
    {
        $manager = $this->user('m@example.com', Role::TEACHER);
        $teacher = $this->user('t@example.com', Role::TEACHER);
        $stranger = $this->user('s@example.com', Role::TEACHER);
        $admin = $this->user('admin@example.com', Role::ADMIN);
        $this->member($manager, InstitutionMember::ROLE_MANAGER);
        $this->member($teacher);

        $can = fn (User $u, string $ability) => Gate::forUser($u)->allows($ability, $this->school);

        $this->assertTrue($can($this->owner, 'update'));
        $this->assertTrue($can($this->owner, 'manageMembers'));
        $this->assertTrue($can($this->owner, 'manageManagers'));
        $this->assertTrue($can($this->owner, 'manageMoney'));
        $this->assertTrue($can($this->owner, 'viewIdDocument'));

        $this->assertTrue($can($manager, 'manageMembers'));
        $this->assertTrue($can($manager, 'manageCohorts'));
        $this->assertFalse($can($manager, 'manageManagers'));
        $this->assertFalse($can($manager, 'manageMoney'), 'the money is the owner\'s alone');
        $this->assertFalse($can($manager, 'update'));

        $this->assertFalse($can($teacher, 'manageMembers'));
        $this->assertFalse($can($teacher, 'manageCohorts'));
        $this->assertFalse($can($stranger, 'manageCohorts'));
        $this->assertFalse($can($stranger, 'viewIdDocument'));

        $this->assertTrue($can($admin, 'review'));
        $this->assertTrue($can($admin, 'viewIdDocument'));
        $this->assertFalse($can($this->owner, 'review'), 'an owner cannot approve their own institution');
    }

    public function test_a_pending_institution_is_private_and_cannot_manage_anything(): void
    {
        $this->school->update(['status' => Institution::STATUS_PENDING]);
        $manager = $this->user('m@example.com', Role::TEACHER);
        $this->member($manager, InstitutionMember::ROLE_MANAGER);
        $stranger = $this->user('s@example.com', Role::STUDENT);

        $this->assertTrue(Gate::forUser($this->owner)->allows('view', $this->school));
        $this->assertFalse(Gate::forUser($stranger)->allows('view', $this->school));
        $this->assertFalse(Gate::forUser($this->owner)->allows('manageMembers', $this->school));
        $this->assertFalse(Gate::forUser($manager)->allows('manageCohorts', $this->school));
        $this->assertFalse(Gate::forUser($this->owner)->allows('manageMoney', $this->school));
        // Still editable while waiting for review, not once suspended.
        $this->assertTrue(Gate::forUser($this->owner)->allows('update', $this->school));
        $this->school->update(['status' => Institution::STATUS_SUSPENDED]);
        $this->assertFalse(Gate::forUser($this->owner)->allows('update', $this->school));
    }

    public function test_an_approved_institution_has_a_public_page(): void
    {
        $this->assertTrue(Gate::allows('view', $this->school));
    }

    public function test_an_institution_account_without_the_right_type_is_not_the_owner(): void
    {
        $this->owner->forceFill(['role' => Role::TEACHER])->save();

        $this->assertFalse(InstitutionAccess::isOwner($this->owner->refresh(), $this->school));
    }

    public function test_institution_managers_see_their_cohorts_speaking_reports(): void
    {
        $teacher = $this->user('t@example.com', Role::TEACHER);
        $manager = $this->user('m@example.com', Role::TEACHER);
        $this->member($teacher);
        $this->member($manager, InstitutionMember::ROLE_MANAGER);
        $cohort = $this->cohort($teacher, ['track' => TeachingTracks::LANGUAGES, 'institution_id' => $this->school->id, 'language' => 'fr', 'cefr_level' => 'A2']);
        $ownCohort = $this->cohort($teacher);

        $get = fn (User $u, StudyCohort $c) => $this->withHeader('Authorization', 'Bearer ' . $u->createToken('t')->plainTextToken)
            ->getJson("/api/v1/teacher/cohorts/{$c->id}/speaking-report");

        $get($teacher, $cohort)->assertOk();
        $this->app['auth']->forgetGuards();
        $get($manager, $cohort)->assertOk();
        $this->app['auth']->forgetGuards();
        $get($manager, $ownCohort)->assertForbidden();
    }

    public function test_track_fields_are_validated_by_track(): void
    {
        $valid = fn (array $data) => Validator::make($data, TeachingTracks::rules())->passes();

        $this->assertTrue($valid(['track' => 'school']));
        $this->assertTrue($valid(['track' => 'languages', 'language' => 'en', 'cefr_level' => 'B2']));
        $this->assertFalse($valid(['track' => 'languages', 'language' => 'en']));
        $this->assertFalse($valid(['track' => 'languages', 'language' => 'xx', 'cefr_level' => 'B2']));
        $this->assertFalse($valid(['track' => 'languages', 'language' => 'en', 'cefr_level' => 'D1']));
        $this->assertTrue($valid(['track' => 'academy', 'field' => 'quran', 'level_label' => 'حفظ جزء عمّ']));
        $this->assertFalse($valid(['track' => 'academy']));
        $this->assertFalse($valid(['track' => 'cooking']));
    }

    public function test_institution_accounts_cannot_register_yet(): void
    {
        $this->postJson('/api/v1/auth/register', [
            'name' => 'School', 'email' => 'new@example.com', 'password' => 'Password123!',
            'password_confirmation' => 'Password123!', 'role' => Role::INSTITUTION,
        ])->assertStatus(422)->assertJsonValidationErrors('role');
    }
}
