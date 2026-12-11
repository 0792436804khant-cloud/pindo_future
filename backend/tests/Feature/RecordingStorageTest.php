<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\PlatformSettings;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Storage;
use Tests\TestCase;

/** Recordings on Hetzner (disk "s3") and the recording retention policy. */
class RecordingStorageTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;
    private StudyCohort $cohort;
    private ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        Storage::fake('s3');
        config(['filesystems.disks.s3.bucket' => 'pindo-recordings', 'filesystems.disks.s3.key' => 'test-key']);

        $this->teacher = User::create(['name' => 'T', 'email' => 't@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::TEACHER]);
        $this->cohort = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => 'C', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        $this->session = ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'L1', 'status' => ClassroomSession::STATUS_ENDED]);
    }

    protected function tearDown(): void
    {
        Carbon::setTestNow();
        parent::tearDown();
    }

    private function recording(string $disk = 'public', ?string $createdAt = null): SessionRecording
    {
        $path = 'recordings/cohort_' . $this->cohort->id . '/S1/' . uniqid() . '.mp4';
        Storage::disk($disk)->put($path, str_repeat('v', 1000));
        $recording = SessionRecording::create([
            'classroom_session_id' => $this->session->id, 'cohort_id' => $this->cohort->id, 'teacher_id' => $this->teacher->id,
            'title' => 'R', 'video_storage_path' => $path, 'storage_disk' => $disk, 'is_published' => true, 'file_size_bytes' => 1000,
        ]);
        if ($createdAt) {
            $recording->forceFill(['created_at' => $createdAt])->saveQuietly();
        }

        return $recording;
    }

    public function test_existing_recordings_move_to_hetzner_and_leave_the_volume(): void
    {
        $recording = $this->recording('public');
        $path = $recording->video_storage_path;

        $this->artisan('pindo:move-recordings-to-cloud')->expectsOutputToContain('Moved 1 recordings')->assertSuccessful();

        $this->assertSame('s3', $recording->fresh()->storage_disk);
        Storage::disk('s3')->assertExists($path);
        Storage::disk('public')->assertMissing($path);

        // Running again does nothing.
        $this->artisan('pindo:move-recordings-to-cloud')->expectsOutputToContain('Moved 0 recordings')->assertSuccessful();
    }

    public function test_moving_refuses_without_hetzner_settings(): void
    {
        config(['filesystems.disks.s3.bucket' => null]);
        $this->recording('public');

        $this->artisan('pindo:move-recordings-to-cloud')->assertFailed();
    }

    public function test_old_recordings_are_announced_then_deleted_a_week_later(): void
    {
        app(PlatformSettings::class)->set('recordings.retention_months', 12);
        Carbon::setTestNow('2026-12-11 10:00');
        $old = $this->recording('s3', '2025-11-01 10:00');      // 13 months old
        $soon = $this->recording('public', '2025-12-14 10:00'); // reaches 12 months in 3 days
        $recent = $this->recording('public', '2026-06-01 10:00');

        $this->artisan('pindo:expire-old-recordings')->assertSuccessful();

        // Day 1: warned, nothing deleted yet.
        $this->assertSame(1, AppNotification::where('user_id', $this->teacher->id)->where('type', 'recordings_expiring')->count());
        $this->assertNotNull($old->fresh());
        $this->assertNotNull($old->fresh()->retention_warned_at);
        $this->assertNotNull($soon->fresh()->retention_warned_at);
        $this->assertNull($recent->fresh()->retention_warned_at);

        // A week later: both expired recordings and their files are gone, the recent one stays.
        Carbon::setTestNow('2026-12-18 11:00');
        $this->artisan('pindo:expire-old-recordings')->assertSuccessful();

        $this->assertNull($old->fresh());
        $this->assertNull($soon->fresh());
        Storage::disk('s3')->assertMissing($old->video_storage_path);
        Storage::disk('public')->assertMissing($soon->video_storage_path);
        $this->assertNotNull($recent->fresh());
        Storage::disk('public')->assertExists($recent->video_storage_path);
        $this->assertSame(1, AppNotification::where('type', 'recordings_expiring')->count(), 'no duplicate warnings');
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'recordings.retention_deleted']);
    }

    public function test_retention_is_off_by_default_and_keeps_everything(): void
    {
        $old = $this->recording('public', '2020-01-01 10:00');

        $this->artisan('pindo:expire-old-recordings')->assertSuccessful();

        $this->assertNotNull($old->fresh());
        $this->assertNull($old->fresh()->retention_warned_at);
        $this->assertSame(0, AppNotification::count());
    }

    public function test_new_recordings_go_to_external_storage_once_its_keys_are_set(): void
    {
        $controller = new class extends \App\Http\Controllers\Api\Teacher\LibraryController {
            public function disk(): string
            {
                return $this->resolveRecordingsDisk();
            }
        };

        config(['filesystems.recordings_disk' => null]);
        $this->assertSame('s3', $controller->disk(), 'keys set → external storage');

        config(['filesystems.disks.s3.key' => null]);
        $this->assertSame('public', $controller->disk(), 'no keys → server volume');

        config(['filesystems.disks.s3.key' => 'test-key', 'filesystems.recordings_disk' => 'public']);
        $this->assertSame('public', $controller->disk(), 'RECORDINGS_DISK=public forces the volume');
    }

    public function test_recordings_on_hetzner_play_through_a_short_lived_link(): void
    {
        $recording = $this->recording('s3');
        $url = \App\Http\Controllers\Api\Student\CohortLibraryController::buildSignedRecordingUrl($recording, $this->teacher->id);

        $response = $this->get($url);
        $this->assertTrue($response->isRedirect() || $response->isOk(), 'status ' . $response->status());
    }
}
