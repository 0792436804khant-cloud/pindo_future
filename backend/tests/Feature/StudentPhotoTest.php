<?php

namespace Tests\Feature;

use App\Models\Role;
use App\Models\User;
use App\Services\AccountDeletionService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** The student's own photo and details on the account page. */
class StudentPhotoTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
    }

    private function user(string $name, string $role = Role::STUDENT, array $extra = []): User
    {
        return User::create(['name' => $name, 'email' => "$name@example.com", 'password' => 'Password123!', 'role' => $role] + $extra)->fresh();
    }

    private function upload(User $user, ?UploadedFile $file = null)
    {
        return $this->actingAs($user, 'sanctum')->postJson('/api/v1/student/photo', ['image' => $file ?? UploadedFile::fake()->image('me.jpg', 300, 300)]);
    }

    public function test_the_photo_is_saved_and_returned_by_the_dashboard_at_once(): void
    {
        $student = $this->user('sara');
        // The dashboard is cached: the new photo must not wait for the cache to end.
        $this->actingAs($student, 'sanctum')->getJson('/api/v1/student/dashboard')->assertOk()->assertJsonPath('data.student.avatar_url', null);

        $url = $this->upload($student)->assertOk()->json('data.avatar_url');

        $path = $student->fresh()->avatar_path;
        Storage::disk('public')->assertExists($path);
        $this->assertStringStartsWith("profile_media/u{$student->id}/photo-", $path);
        $this->assertStringEndsWith($path, $url);
        $this->getJson('/api/v1/student/dashboard')->assertJsonPath('data.student.avatar_url', $url);
    }

    public function test_a_new_photo_replaces_the_old_file_and_removing_deletes_it(): void
    {
        $student = $this->user('sara');
        $this->upload($student)->assertOk();
        $first = $student->fresh()->avatar_path;
        $this->upload($student)->assertOk();
        $second = $student->fresh()->avatar_path;

        $this->assertNotSame($first, $second);
        Storage::disk('public')->assertMissing($first);
        Storage::disk('public')->assertExists($second);

        $this->deleteJson('/api/v1/student/photo')->assertOk();
        Storage::disk('public')->assertMissing($second);
        $this->assertNull($student->fresh()->avatar_path);
        $this->getJson('/api/v1/student/dashboard')->assertJsonPath('data.student.avatar_url', null);
    }

    public function test_only_a_signed_in_student_changes_it_and_only_with_an_image(): void
    {
        $this->postJson('/api/v1/student/photo')->assertUnauthorized();
        $teacher = $this->user('teacher', Role::TEACHER);
        $this->upload($teacher)->assertForbidden();
        $this->actingAs($teacher, 'sanctum')->deleteJson('/api/v1/student/photo')->assertForbidden();

        $student = $this->user('sara');
        $this->upload($student, UploadedFile::fake()->create('page.html', 5, 'text/html'))->assertStatus(422)->assertJsonValidationErrors('image');
        $this->upload($student, UploadedFile::fake()->image('big.jpg')->size(7000))->assertStatus(422);
        $this->actingAs($student, 'sanctum')->postJson('/api/v1/student/photo')->assertStatus(422);
        $this->assertNull($student->fresh()->avatar_path);
    }

    public function test_the_photo_goes_with_the_account(): void
    {
        $student = $this->user('sara');
        $this->upload($student)->assertOk();
        $path = $student->fresh()->avatar_path;

        app(AccountDeletionService::class)->delete($student->fresh());

        Storage::disk('public')->assertMissing($path);
    }

    public function test_the_dashboard_returns_only_what_the_student_really_gave(): void
    {
        $this->actingAs($this->user('sara'), 'sanctum')->getJson('/api/v1/student/dashboard')
            ->assertJsonPath('data.student.wilaya', null)->assertJsonPath('data.student.academic_level', null);
        $this->actingAs($this->user('omar', Role::STUDENT, ['wilaya' => 25, 'academic_level' => '3 ثانوي', 'stream' => 'رياضيات']), 'sanctum')
            ->getJson('/api/v1/student/dashboard')
            ->assertJsonPath('data.student.wilaya', 25)
            ->assertJsonPath('data.student.academic_level', '3 ثانوي')
            ->assertJsonPath('data.student.stream', 'رياضيات');
    }

    public function test_the_address_of_the_photo_file_is_hidden_from_everyone_else(): void
    {
        $student = $this->user('sara');
        $this->upload($student)->assertOk();

        $this->assertArrayNotHasKey('avatar_path', $student->fresh()->toArray());
    }
}
