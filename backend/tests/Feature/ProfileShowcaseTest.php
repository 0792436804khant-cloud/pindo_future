<?php

namespace Tests\Feature;

use App\Models\Institution;
use App\Models\ProfileItem;
use App\Models\ProfileStory;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherPlatform;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** Saved showcase of teachers and institutions: photo, cover, stories, items, and public pages. */
class ProfileShowcaseTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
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

    private function guest(): static
    {
        $this->app['auth']->forgetGuards();
        $this->flushHeaders();

        return $this;
    }

    private function teacher(string $email = 'teacher@example.com', string $code = 'TCH_ONE'): User
    {
        return $this->user($email, Role::TEACHER, ['teacher_id' => $code]);
    }

    private function school(string $status = Institution::STATUS_APPROVED): array
    {
        $owner = $this->user('owner@example.com', Role::INSTITUTION);
        $school = Institution::create([
            'owner_id' => $owner->id, 'type' => Institution::TYPE_LANGUAGE_SCHOOL, 'name' => 'Lingua',
            'status' => $status, 'id_document_path' => 'institution_ids/1/card.jpg',
        ]);

        return [$owner, $school];
    }

    /* ------------------------------------------------------------ teacher */

    public function test_teacher_photo_and_cover_are_saved_and_returned_by_the_dashboard(): void
    {
        $teacher = $this->teacher();

        $avatar = $this->as($teacher)->post('/api/v1/profile/images', [
            'slot' => 'avatar', 'image' => UploadedFile::fake()->image('me.jpg', 400, 400),
        ], ['Accept' => 'application/json'])->assertOk()->json('data.url');
        $cover = $this->as($teacher)->post('/api/v1/profile/images', [
            'slot' => 'cover', 'image' => UploadedFile::fake()->image('cover.png', 1200, 400),
        ], ['Accept' => 'application/json'])->assertOk()->json('data.url');

        $settings = TeacherPlatform::where('user_id', $teacher->id)->first()->settings;
        Storage::disk('public')->assertExists($settings['avatar_path']);
        Storage::disk('public')->assertExists($settings['cover_path']);
        $this->assertSame($avatar, $settings['avatar_url']);

        $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()
            ->assertJsonPath('data.teacher.avatar_url', $avatar)
            ->assertJsonPath('data.teacher.cover_image_url', $cover);

        // A new cover replaces the old file.
        $oldPath = $settings['cover_path'];
        $this->as($teacher)->post('/api/v1/profile/images', [
            'slot' => 'cover', 'image' => UploadedFile::fake()->image('cover2.png', 1200, 400),
        ], ['Accept' => 'application/json'])->assertOk();
        Storage::disk('public')->assertMissing($oldPath);
    }

    public function test_teacher_stories_are_saved_shown_publicly_and_expire(): void
    {
        $teacher = $this->teacher();

        $this->as($teacher)->post('/api/v1/profile/stories', [
            'media_type' => 'image', 'text' => 'حصة الليلة', 'media' => UploadedFile::fake()->image('s.jpg'),
            'link_url' => 'https://example.com/live', 'link_title' => 'احجز مكانك', 'is_live_alert' => '1',
        ], ['Accept' => 'application/json'])->assertCreated()
            ->assertJsonPath('data.media_type', 'image')
            ->assertJsonPath('data.is_live_alert', true)
            ->assertJsonPath('data.custom_link_title', 'احجز مكانك');

        $this->as($teacher)->post('/api/v1/profile/stories', [
            'media_type' => 'video', 'media' => UploadedFile::fake()->create('clip.mp4', 2048, 'video/mp4'),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.media_type', 'video');

        $this->as($teacher)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'مرحباً'])->assertCreated();

        $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()->assertJsonCount(3, 'data.teacher.stories');
        $this->guest()->getJson('/api/v1/teachers/TCH_ONE/public')->assertOk()->assertJsonCount(3, 'data.platform.stories');

        // Expired stories disappear and their files are removed on the next post.
        $old = ProfileStory::where('media_type', 'image')->first();
        $old->update(['expires_at' => now()->subMinute()]);
        $this->guest()->getJson('/api/v1/teachers/TCH_ONE/public')->assertJsonCount(2, 'data.platform.stories');

        Cache::flush();
        $this->as($teacher)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'جديد'])->assertCreated();
        $this->assertDatabaseMissing('profile_stories', ['id' => $old->id]);
        Storage::disk('public')->assertMissing($old->media_path);
    }

    public function test_story_validation(): void
    {
        $teacher = $this->teacher();

        $this->as($teacher)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => ' '])->assertStatus(422);
        $this->as($teacher)->postJson('/api/v1/profile/stories', ['media_type' => 'image'])->assertStatus(422);
        $this->as($teacher)->post('/api/v1/profile/stories', [
            'media_type' => 'video', 'media' => UploadedFile::fake()->create('big.mp4', 40000, 'video/mp4'),
        ], ['Accept' => 'application/json'])->assertStatus(422)->assertJsonValidationErrors('media');
        $this->as($teacher)->post('/api/v1/profile/stories', [
            'media_type' => 'image', 'media' => UploadedFile::fake()->create('page.html', 10, 'text/html'),
        ], ['Accept' => 'application/json'])->assertStatus(422);
    }

    public function test_teacher_items_are_saved_and_only_the_owner_deletes_them(): void
    {
        $teacher = $this->teacher();
        $other = $this->teacher('other@example.com', 'TCH_TWO');

        $this->as($teacher)->postJson('/api/v1/profile/items', [
            'kind' => 'workplace', 'name' => 'ثانوية الحرية', 'role' => 'أستاذ رياضيات', 'is_current' => true,
            'secret' => 'dropped',
        ])->assertCreated()->assertJsonPath('data.name', 'ثانوية الحرية')->assertJsonMissingPath('data.secret');
        $result = $this->as($teacher)->postJson('/api/v1/profile/items', [
            'kind' => 'student_result', 'student_name' => 'سارة', 'exam' => 'بكالوريا', 'mark' => 19.5,
        ])->assertCreated()->json('data.id');
        $this->as($teacher)->postJson('/api/v1/profile/items', [
            'kind' => 'cohort_schedule', 'cohort_name' => 'فوج التميز', 'days_and_times' => 'السبت 14:00',
        ])->assertCreated();
        $this->as($teacher)->post('/api/v1/profile/items', [
            'kind' => 'gallery', 'caption' => 'شهادة', 'media' => UploadedFile::fake()->create('cert.pdf', 100, 'application/pdf'),
        ], ['Accept' => 'application/json'])->assertCreated()->assertJsonPath('data.file_name', 'cert.pdf');

        $this->as($teacher)->postJson('/api/v1/profile/items', ['kind' => 'workplace'])->assertStatus(422);
        $this->as($teacher)->postJson('/api/v1/profile/items', ['kind' => 'gallery', 'caption' => 'x'])->assertStatus(422);

        $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()
            ->assertJsonCount(1, 'data.teacher.workplaces')
            ->assertJsonCount(1, 'data.teacher.student_results')
            ->assertJsonCount(1, 'data.teacher.cohort_schedules')
            ->assertJsonCount(1, 'data.teacher.gallery')
            ->assertJsonPath('data.teacher.student_results.0.mark', 19.5);

        $this->as($other)->deleteJson("/api/v1/profile/items/{$result}")->assertNotFound();
        $this->as($teacher)->deleteJson("/api/v1/profile/items/{$result}")->assertOk();
        $this->assertDatabaseMissing('profile_items', ['id' => $result]);
    }

    public function test_students_and_parents_cannot_edit_a_showcase(): void
    {
        $student = $this->user('kid@example.com', Role::STUDENT);

        $this->as($student)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'hi'])->assertForbidden();
        $this->as($student)->postJson('/api/v1/profile/items', ['kind' => 'workplace', 'name' => 'x'])->assertForbidden();
        $this->as($student)->getJson('/api/v1/profile/showcase')->assertForbidden();
        $this->guest()->getJson('/api/v1/profile/showcase')->assertUnauthorized();
    }

    /* ------------------------------------------------------------ institution */

    public function test_institution_showcase_is_saved_and_public(): void
    {
        [$owner, $school] = $this->school();

        $this->as($owner)->patchJson('/api/v1/institution', [
            'headline' => 'تعلّم الفرنسية بثقة', 'years_of_experience' => 12, 'address' => 'حي الدقسي',
            'facebook_url' => 'https://facebook.com/lingua',
        ])->assertOk()->assertJsonPath('data.headline', 'تعلّم الفرنسية بثقة');

        $logo = $this->as($owner)->post('/api/v1/profile/images', [
            'slot' => 'avatar', 'image' => UploadedFile::fake()->image('logo.png', 300, 300),
        ], ['Accept' => 'application/json'])->assertOk()->json('data.url');
        $this->as($owner)->post('/api/v1/profile/images', [
            'slot' => 'cover', 'image' => UploadedFile::fake()->image('cover.jpg', 1200, 400),
        ], ['Accept' => 'application/json'])->assertOk();

        $story = $this->as($owner)->post('/api/v1/profile/stories', [
            'media_type' => 'image', 'text' => 'تسجيلات DELF', 'media' => UploadedFile::fake()->image('s.jpg'),
        ], ['Accept' => 'application/json'])->assertCreated()->json('data.id');
        $this->as($owner)->postJson('/api/v1/profile/items', [
            'kind' => 'student_result', 'student_name' => 'أمين', 'exam' => 'DELF', 'grade_label' => 'B2',
        ])->assertCreated();

        $this->assertDatabaseHas('profile_stories', ['id' => $story, 'institution_id' => $school->id, 'user_id' => $owner->id]);
        Storage::disk('public')->assertExists($school->fresh()->cover_path);

        $this->as($owner)->getJson('/api/v1/profile/showcase')->assertOk()->assertJsonCount(1, 'data.stories');

        $this->guest()->getJson("/api/v1/institutions/{$school->slug}")->assertOk()
            ->assertJsonPath('data.logo_url', $logo)
            ->assertJsonPath('data.headline', 'تعلّم الفرنسية بثقة')
            ->assertJsonPath('data.years_of_experience', 12)
            ->assertJsonCount(1, 'data.stories')
            ->assertJsonPath('data.student_results.0.grade_label', 'B2');

        // The owner's own teacher showcase is separate from the institution's.
        $this->assertSame(0, ProfileStory::whereNull('institution_id')->count());

        // Story views are counted for anyone.
        $this->guest()->postJson("/api/v1/stories/{$story}/view")->assertOk()->assertJsonPath('data.views_count', 1);
    }

    public function test_a_student_result_holds_several_photos_and_deleting_it_removes_them(): void
    {
        [$owner, $school] = $this->school();

        $item = $this->as($owner)->post('/api/v1/profile/items', [
            'kind' => 'student_result', 'student_name' => 'ليلى', 'exam' => 'IELTS', 'grade_label' => '7.5',
            'photos' => [
                UploadedFile::fake()->image('certificate.jpg', 800, 600),
                UploadedFile::fake()->image('ceremony.png', 800, 600),
            ],
        ], ['Accept' => 'application/json'])->assertCreated()
            ->assertJsonCount(2, 'data.photos')
            ->json('data');

        $paths = \App\Models\ProfileItem::findOrFail($item['id'])->photo_paths;
        $this->assertCount(2, $paths);
        foreach ($paths as $path) {
            Storage::disk('public')->assertExists($path);
        }
        $this->guest()->getJson("/api/v1/institutions/{$school->slug}")->assertOk()
            ->assertJsonCount(2, 'data.student_results.0.photos');

        // Seven photos are too many, a PDF is not a photo, and other kinds take no photos.
        $this->as($owner)->post('/api/v1/profile/items', [
            'kind' => 'student_result', 'student_name' => 'x', 'exam' => 'y',
            'photos' => array_map(fn ($i) => UploadedFile::fake()->image("p{$i}.jpg"), range(1, 7)),
        ], ['Accept' => 'application/json'])->assertStatus(422)->assertJsonValidationErrors('photos');
        $this->as($owner)->post('/api/v1/profile/items', [
            'kind' => 'student_result', 'student_name' => 'x', 'exam' => 'y',
            'photos' => [UploadedFile::fake()->create('a.pdf', 10, 'application/pdf')],
        ], ['Accept' => 'application/json'])->assertStatus(422)->assertJsonValidationErrors('photos.0');
        $this->as($owner)->post('/api/v1/profile/items', [
            'kind' => 'workplace', 'name' => 'x', 'photos' => [UploadedFile::fake()->image('p.jpg')],
        ], ['Accept' => 'application/json'])->assertStatus(422)->assertJsonValidationErrors('photos');

        $this->as($owner)->deleteJson("/api/v1/profile/items/{$item['id']}")->assertOk();
        foreach ($paths as $path) {
            Storage::disk('public')->assertMissing($path);
        }
    }

    public function test_a_suspended_institution_cannot_edit_its_showcase(): void
    {
        [$owner] = $this->school(Institution::STATUS_SUSPENDED);

        $this->as($owner)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'hi'])->assertForbidden();
    }

    /* ------------------------------------------------------------ privacy */

    public function test_public_pages_never_send_a_teachers_payout_details(): void
    {
        $teacher = $this->teacher();
        TeacherPlatform::create(['user_id' => $teacher->id, 'headline' => 'Prof', 'settings' => [
            'avatar_url' => 'https://example.com/a.jpg',
            'payout_accounts' => ['ccp_account' => '0021234567 89', 'bank_account_rib' => '00799999000123456789'],
        ]]);
        StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'Maths', 'subject' => 'Maths', 'academic_level' => '3AS',
            'is_active' => true, 'monthly_price' => 2000, 'included_sessions_count' => 4]);

        $public = $this->guest()->getJson('/api/v1/teachers/TCH_ONE/public')->assertOk();
        $this->assertStringNotContainsString('0021234567', $public->getContent());
        $public->assertJsonPath('data.platform.settings.avatar_url', 'https://example.com/a.jpg');

        $cohorts = $this->guest()->getJson('/api/v1/cohorts')->assertOk();
        $this->assertStringNotContainsString('0021234567', $cohorts->getContent());
        $this->assertStringNotContainsString('00799999000123456789', $cohorts->getContent());

        // The teacher still sees their own payout details where they manage them.
        $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()
            ->assertJsonPath('data.teacher.payout_accounts.ccp_account', '0021234567 89');
    }

    public function test_platform_settings_cannot_overwrite_payout_details_or_file_paths(): void
    {
        $teacher = $this->teacher();
        TeacherPlatform::create(['user_id' => $teacher->id, 'settings' => [
            'payout_accounts' => ['ccp_account' => '111'], 'cover_path' => 'profile_media/u1/cover-a.jpg',
        ]]);

        $this->as($teacher)->putJson('/api/v1/teacher/platform', ['settings' => [
            'payout_accounts' => ['ccp_account' => '999'], 'cover_path' => 'profile_media/u2/cover-b.jpg',
            'cover_image_url' => 'https://images.example.com/c.jpg',
        ]])->assertOk();

        $settings = TeacherPlatform::where('user_id', $teacher->id)->first()->settings;
        $this->assertSame('111', $settings['payout_accounts']['ccp_account']);
        $this->assertSame('profile_media/u1/cover-a.jpg', $settings['cover_path']);
        $this->assertSame('https://images.example.com/c.jpg', $settings['cover_image_url']);
    }

    public function test_teacher_profile_edits_are_saved_and_returned(): void
    {
        $teacher = $this->teacher();

        $this->as($teacher)->putJson('/api/v1/teacher/platform', [
            'name' => 'أ. سمير', 'headline' => 'أستاذ رياضيات', 'bio' => 'خبرة في البكالوريا', 'years_of_experience' => 9,
            'settings' => ['facebook_url' => 'https://facebook.com/samir', 'wilaya_label' => 'قسنطينة'],
        ])->assertOk();
        $this->as($teacher)->putJson('/api/v1/teacher/platform', ['settings' => ['facebook_url' => 'not a link']])->assertStatus(422);

        $this->as($teacher)->getJson('/api/v1/teacher/dashboard')->assertOk()
            ->assertJsonPath('data.teacher.name', 'أ. سمير')
            ->assertJsonPath('data.teacher.bio', 'خبرة في البكالوريا')
            ->assertJsonPath('data.teacher.years_of_experience', 9)
            ->assertJsonPath('data.teacher.wilaya', 'قسنطينة')
            ->assertJsonPath('data.teacher.facebook_url', 'https://facebook.com/samir');
    }

    public function test_the_stories_feed_puts_the_students_own_teachers_first(): void
    {
        $mine = $this->teacher();
        $other = $this->teacher('other@example.com', 'TCH_TWO');
        [$owner, $school] = $this->school();
        $pending = Institution::create([
            'owner_id' => $this->user('p@example.com', Role::INSTITUTION)->id, 'type' => Institution::TYPE_ACADEMY,
            'name' => 'Pending', 'status' => Institution::STATUS_PENDING,
        ]);
        $student = $this->user('kid@example.com', Role::STUDENT);
        $cohort = StudyCohort::create(['teacher_id' => $mine->id, 'name' => 'Maths', 'subject' => 'Maths', 'academic_level' => '3AS',
            'is_active' => true, 'monthly_price' => 2000, 'included_sessions_count' => 4]);
        \App\Models\CohortMember::create(['cohort_id' => $cohort->id, 'student_id' => $student->id, 'status' => 'active']);

        $this->as($mine)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'mine 1'])->assertCreated();
        $this->as($mine)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'mine 2'])->assertCreated();
        $this->as($owner)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'school'])->assertCreated();
        $this->as($other)->postJson('/api/v1/profile/stories', ['media_type' => 'text', 'text' => 'other', 'is_live_alert' => true])->assertCreated();
        ProfileStory::create(['user_id' => $pending->owner_id, 'institution_id' => $pending->id, 'media_type' => 'text', 'text' => 'hidden', 'expires_at' => now()->addHour()]);

        $feed = $this->as($student)->getJson('/api/v1/stories/feed')->assertOk()->json('data');

        $this->assertCount(3, $feed);
        $this->assertSame('teacher', $feed[0]['owner_type']);
        $this->assertSame($mine->id, $feed[0]['owner_id']);
        $this->assertTrue($feed[0]['is_mine']);
        $this->assertSame(['mine 1', 'mine 2'], array_column($feed[0]['stories'], 'text'));
        $this->assertSame($other->id, $feed[1]['owner_id'], 'live alerts come next');
        $this->assertSame('institution', $feed[2]['owner_type']);
        $this->assertSame($school->slug, $feed[2]['slug']);
    }
}
