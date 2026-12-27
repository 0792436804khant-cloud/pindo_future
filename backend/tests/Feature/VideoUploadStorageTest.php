<?php

namespace Tests\Feature;

use App\Models\LiveAlert;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\User;
use App\Services\Library\ChunkedUploads;
use App\Services\Library\StorageSpace;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/** Long videos: sent in parts, twice, too often, or when the storage is almost full. */
class VideoUploadStorageTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        Storage::fake('public');
        $this->teacher = User::create(['name' => 'أستاذ', 'email' => 't@test.dz', 'password' => 'password123', 'role' => Role::TEACHER]);
        $this->actingAs($this->teacher, 'sanctum');
    }

    /** A volume with this much space, whatever the disk of the machine that runs the tests. */
    private function volume(int $freeMb, int $totalMb = 5000): void
    {
        $this->app->instance(StorageSpace::class, new class($freeMb, $totalMb) extends StorageSpace
        {
            public function __construct(private int $freeMb, private int $totalMb) {}

            public function freeBytes(string $disk = 'public'): ?int
            {
                return $this->freeMb * 1048576;
            }

            public function totalBytes(string $disk = 'public'): ?int
            {
                return $this->totalMb * 1048576;
            }
        });
    }

    private function open(int $bytes = 10, int $partSize = 4): TestResponse
    {
        return $this->postJson('/api/v1/teacher/recordings/uploads/init', [
            'title' => 'حصة', 'filename' => 'a.mp4', 'total_size_bytes' => $bytes,
            'total_chunks' => (int) ceil($bytes / $partSize), 'chunk_size_bytes' => $partSize,
        ]);
    }

    private function part(string $id, int $index, string $content): TestResponse
    {
        return $this->post("/api/v1/teacher/recordings/uploads/{$id}/chunk", [
            'chunk_index' => $index, 'chunk_file' => UploadedFile::fake()->createWithContent('p', $content),
        ], ['Accept' => 'application/json']);
    }

    public function test_a_video_sent_in_parts_is_joined_once_even_when_the_phone_asks_again(): void
    {
        $this->volume(4000);
        $id = $this->open()->assertCreated()->json('upload_id');
        foreach (['aaaa', 'bbbb', 'cc'] as $i => $content) {
            $this->part($id, $i, $content)->assertOk();
        }
        $first = $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertCreated();
        $second = $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertCreated();

        $this->assertSame($first->json('recording.id'), $second->json('recording.id'));
        $this->assertSame(1, SessionRecording::count());
        $path = SessionRecording::first()->video_storage_path;
        $this->assertSame('aaaabbbbcc', Storage::disk('public')->get($path));
        $this->assertSame([$path], Storage::disk('public')->allFiles('recordings'));
        $this->assertSame([], Storage::disk('local')->directories('chunked_uploads'));
    }

    public function test_half_a_part_is_refused_at_once_and_can_be_sent_again(): void
    {
        $this->volume(4000);
        $id = $this->open()->json('upload_id');
        $this->part($id, 0, 'aa')->assertStatus(408); // the app sends it again by itself
        $this->part($id, 0, 'aaaaaaaaaa')->assertStatus(408);
        $this->part($id, 3, 'aaaa')->assertStatus(422);
        $this->part($id, 0, 'aaaa')->assertOk();
        $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertStatus(422)->assertJsonPath('missing_chunks', [1, 2]);
    }

    public function test_a_failure_while_joining_keeps_the_parts(): void
    {
        $this->volume(4000);
        $id = $this->open(4)->json('upload_id');
        $this->part($id, 0, 'aaaa')->assertOk();
        $this->volume(100); // the volume filled up meanwhile
        $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertStatus(422);
        $this->assertSame(0, SessionRecording::count());

        $this->volume(4000);
        $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertCreated();
    }

    public function test_another_teacher_cannot_touch_the_upload(): void
    {
        $this->volume(4000);
        $id = $this->open()->json('upload_id');
        $other = User::create(['name' => 'آخر', 'email' => 'o@test.dz', 'password' => 'password123', 'role' => Role::TEACHER]);
        $this->actingAs($other, 'sanctum');
        $this->part($id, 0, 'aaaa')->assertNotFound();
        $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertNotFound();
    }

    public function test_videos_stop_before_the_volume_is_full_and_the_administration_is_warned(): void
    {
        $this->volume(700);
        $this->open(200 * 1048576, 8 * 1048576)->assertStatus(422)->assertJsonFragment(['status' => 'error']);
        $alert = LiveAlert::open()->where('type', LiveAlert::STORAGE_LOW)->sole();
        $this->assertStringContainsString('86%', $alert->message);
        $this->open(50 * 1048576, 8 * 1048576)->assertCreated();

        $this->volume(4000);
        app(StorageSpace::class)->check();
        $this->assertSame(0, LiveAlert::open()->count());
        $this->volume(900);
        app(StorageSpace::class)->check();
        $this->assertSame('warning', $alert->fresh()->severity);
        $this->assertNull($alert->fresh()->resolved_at);
    }

    public function test_one_teacher_cannot_open_uploads_without_end_and_abandoned_ones_go(): void
    {
        $this->volume(4000);
        for ($i = 0; $i < 6; $i++) {
            $this->open()->assertCreated();
        }
        $this->open()->assertStatus(422);

        $this->travel(3)->hours();
        $this->open()->assertCreated();
        $this->travel(3)->days();
        $this->assertSame(1, app(ChunkedUploads::class)->removeAbandoned());
    }

    public function test_an_older_app_that_does_not_tell_its_part_size_still_works(): void
    {
        $this->volume(4000);
        $id = $this->postJson('/api/v1/teacher/recordings/uploads/init', [
            'title' => 'حصة', 'filename' => 'a.webm', 'total_size_bytes' => 10, 'total_chunks' => 2,
        ])->assertCreated()->json('upload_id');
        $this->part($id, 0, 'aaaaaaaa')->assertOk();
        $this->part($id, 1, 'bb')->assertOk();
        $this->postJson("/api/v1/teacher/recordings/uploads/{$id}/complete")->assertCreated();
    }
}
