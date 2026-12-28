<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\TeacherFollower;
use App\Models\User;
use App\Services\Cohorts\FreeCohortService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** The teacher's page: students follow it, see its cohorts, and hear about each new one once. */
class TeacherFollowTest extends TestCase
{
    use ControlTestHelpers, RefreshDatabase;

    private User $teacher;

    private User $student;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seedAccess();
        $this->teacher = $this->makeUser('teacher', ['name' => 'أستاذ الرياضيات', 'teacher_id' => 'TCH_FOLLOW']);
        $this->student = $this->makeUser('student');
    }

    private function cohort(array $extra = []): StudyCohort
    {
        return StudyCohort::create($extra + [
            'teacher_id' => $this->teacher->id, 'name' => 'فوج البكالوريا', 'subject' => 'الرياضيات', 'academic_level' => '3AS',
            'sells_bundle' => true, 'bundle_price' => 2500, 'is_active' => true, 'max_students' => 30,
        ])->refresh();
    }

    private function follow(?User $student = null)
    {
        return $this->actingAs($student ?? $this->student, 'sanctum')->postJson('/api/v1/student/followed-teachers/TCH_FOLLOW');
    }

    private function told(): int
    {
        return AppNotification::where('type', AppNotification::TYPE_TEACHER_NEW_COHORT)->count();
    }

    public function test_a_student_follows_and_leaves_a_page(): void
    {
        $this->follow()->assertOk()->assertJsonPath('data', ['is_following' => true, 'followers' => 1]);
        $this->follow()->assertOk()->assertJsonPath('data.followers', 1);
        $this->cohort();

        $this->getJson('/api/v1/teachers/TCH_FOLLOW/public')->assertOk()
            ->assertJsonPath('data.is_following', true)
            ->assertJsonPath('data.metrics.followers', 1)
            ->assertJsonPath('data.metrics.open_cohorts', 1);
        $this->getJson('/api/v1/student/followed-teachers')->assertOk()
            ->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.teacher_id', 'TCH_FOLLOW')
            ->assertJsonPath('data.0.open_cohorts', 1);

        $this->deleteJson('/api/v1/student/followed-teachers/TCH_FOLLOW')->assertOk()
            ->assertJsonPath('data', ['is_following' => false, 'followers' => 0]);
        $this->getJson('/api/v1/student/followed-teachers')->assertJsonCount(0, 'data');
    }

    public function test_only_students_follow_and_only_real_teachers_are_followed(): void
    {
        $this->postJson('/api/v1/student/followed-teachers/TCH_FOLLOW')->assertUnauthorized();
        $this->follow($this->makeUser('teacher'))->assertForbidden();
        $this->follow($this->makeUser('parent'))->assertForbidden();
        $this->actingAs($this->student, 'sanctum')->postJson('/api/v1/student/followed-teachers/TCH_NOBODY')->assertNotFound();
        $this->teacher->forceFill(['suspended_at' => now()])->save();
        $this->follow()->assertNotFound();
        $this->assertSame(0, TeacherFollower::count());
    }

    public function test_the_page_stays_public_and_counts_cohort_students(): void
    {
        $cohort = $this->cohort();
        CohortMember::create(['cohort_id' => $cohort->id, 'student_id' => $this->student->id, 'status' => 'active', 'joined_at' => now()]);

        $this->getJson('/api/v1/teachers/TCH_FOLLOW/public')->assertOk()
            ->assertJsonPath('data.is_following', false)
            ->assertJsonPath('data.metrics.total_enrolled_students', 1)
            ->assertJsonPath('data.platform.headline', 'أستاذ في منصة Pindo Future');
        $this->getJson("/api/v1/cohorts?teacher_id={$this->teacher->id}")->assertOk()->assertJsonPath('data.0.id', $cohort->id)
            ->assertJsonMissingPath('data.0.followers_told_at');
    }

    public function test_followers_hear_about_a_new_cohort_once(): void
    {
        $this->follow();
        $this->makeUser('student');
        $cohort = $this->cohort();

        $this->assertSame(1, $this->told());
        $note = AppNotification::where('type', AppNotification::TYPE_TEACHER_NEW_COHORT)->first();
        $this->assertSame([$this->student->id, 'TCH_FOLLOW', $cohort->id], [$note->user_id, $note->data['teacher_id'], $note->data['cohort_id']]);

        $cohort->update(['name' => 'اسم آخر']);
        $cohort->update(['is_active' => false]);
        $cohort->update(['is_active' => true]);
        $this->assertSame(1, $this->told());
    }

    public function test_a_hidden_cohort_is_announced_only_when_it_opens(): void
    {
        $this->follow();
        $cohort = $this->cohort(['is_active' => false]);
        $this->assertSame(0, $this->told());
        $cohort->update(['is_active' => true]);
        $this->assertSame(1, $this->told());
    }

    public function test_a_free_cohort_is_announced_after_the_administration_agrees(): void
    {
        $this->follow();
        $cohort = $this->cohort(['bundle_price' => 0]);
        $this->assertSame(0, $this->told());
        app(FreeCohortService::class)->approve($cohort, $this->superAdmin());
        $this->assertSame(1, $this->told());
    }

    public function test_the_cohort_of_a_school_under_review_is_not_announced(): void
    {
        $this->follow();
        $owner = $this->makeUser('institution');
        $school = Institution::create(['owner_id' => $owner->id, 'name' => 'مدرسة', 'slug' => 'school-x', 'type' => 'school', 'status' => 'pending', 'wilaya' => 25]);
        $cohort = $this->cohort(['institution_id' => $school->id]);
        $this->assertSame(0, $this->told());
        $school->forceFill(['status' => Institution::STATUS_APPROVED])->save();
        $cohort->fresh()->update(['name' => 'فوج المدرسة']);
        $this->assertSame(1, $this->told());
    }

    public function test_the_web_page_leads_to_the_teacher_in_the_app(): void
    {
        $cohort = $this->cohort();
        $this->get('/teacher/TCH_FOLLOW')->assertOk()->assertSee("/app/?teacher=TCH_FOLLOW&amp;cohort={$cohort->id}", false)->assertSee('انضم إلى هذا الفوج');
    }
}
