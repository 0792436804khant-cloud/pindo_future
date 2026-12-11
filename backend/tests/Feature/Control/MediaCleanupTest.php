<?php

namespace Tests\Feature\Control;

use App\Filament\Pages\DatabaseBackups;
use App\Models\ClassroomSession;
use App\Models\CohortChatMessage;
use App\Models\CohortMaterial;
use App\Models\Order;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\MediaCleanupService;
use Filament\Facades\Filament;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Livewire\Livewire;
use Tests\TestCase;

/** Uploaded files go together with the cohort, session or account that owns them. */
class MediaCleanupTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $teacher;
    private User $student;
    private StudyCohort $cohort;
    private ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        Storage::fake('local');

        $this->teacher = User::create(['name' => 'T', 'email' => 't@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::TEACHER]);
        $this->student = User::create(['name' => 'S', 'email' => 's@pindofuture.test', 'password' => bcrypt('x'), 'role' => Role::STUDENT]);
        $this->cohort = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => 'C', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        $this->session = ClassroomSession::create(['user_id' => $this->teacher->id, 'cohort_id' => $this->cohort->id, 'title' => 'L1', 'status' => ClassroomSession::STATUS_ENDED]);
    }

    private function file(string $path): string
    {
        Storage::disk('public')->put($path, 'x');

        return $path;
    }

    private function recording(): string
    {
        $path = $this->file("recordings/cohort_{$this->cohort->id}/S1/rec.mp4");
        SessionRecording::create([
            'classroom_session_id' => $this->session->id, 'cohort_id' => $this->cohort->id, 'teacher_id' => $this->teacher->id,
            'title' => 'R', 'video_storage_path' => $path, 'storage_disk' => 'public', 'is_published' => true,
        ]);

        return $path;
    }

    private function material(): string
    {
        $path = $this->file("materials/cohort_{$this->cohort->id}/m.pdf");
        CohortMaterial::create(['cohort_id' => $this->cohort->id, 'teacher_id' => $this->teacher->id, 'title' => 'M', 'file_path' => $path]);

        return $path;
    }

    private function chatImage(User $sender): string
    {
        $path = $this->file('chat_media/' . $sender->id . '.png');
        CohortChatMessage::create(['cohort_id' => $this->cohort->id, 'sender_id' => $sender->id, 'sender_role' => 'student', 'text' => '', 'message_type' => 'image', 'image_url' => '/storage/' . $path, 'reactions' => []]);

        return $path;
    }

    private function receipt(): string
    {
        $path = $this->file('receipts/r.png');
        Order::create(['user_id' => $this->student->id, 'cohort_id' => $this->cohort->id, 'order_number' => 'ORD-1', 'amount' => 2000, 'total_amount' => 2000, 'status' => 'pending', 'receipt_image_path' => $path]);

        return $path;
    }

    public function test_deleting_a_cohort_removes_its_videos_materials_and_chat_files_but_keeps_receipts(): void
    {
        $video = $this->recording();
        $pdf = $this->material();
        $image = $this->chatImage($this->student);
        $receipt = $this->receipt();

        $this->cohort->delete();

        Storage::disk('public')->assertMissing([$video, $pdf, $image]);
        Storage::disk('public')->assertExists($receipt);
    }

    public function test_deleting_a_session_removes_its_recording_file_only(): void
    {
        $video = $this->recording();
        $pdf = $this->material();

        $this->session->delete();

        Storage::disk('public')->assertMissing($video);
        Storage::disk('public')->assertExists($pdf);
    }

    public function test_deleting_an_account_removes_its_chat_uploads_and_receipts(): void
    {
        $mine = $this->chatImage($this->student);
        $theirs = $this->chatImage($this->teacher);
        $receipt = $this->receipt();

        $this->student->delete();

        Storage::disk('public')->assertMissing([$mine, $receipt]);
        Storage::disk('public')->assertExists($theirs);
    }

    public function test_deleting_a_teacher_removes_their_cohort_files(): void
    {
        $video = $this->recording();
        $pdf = $this->material();

        $this->teacher->delete();

        Storage::disk('public')->assertMissing([$video, $pdf]);
    }

    public function test_left_over_files_are_found_only_when_unused_and_older_than_48_hours(): void
    {
        $used = $this->recording();
        $orphanOld = $this->file('recordings/cohort_99/S9/old.mp4');
        $orphanNew = $this->file('chat_media/new.png');
        touch(Storage::disk('public')->path($orphanOld), now()->subDays(3)->getTimestamp());
        touch(Storage::disk('public')->path($used), now()->subDays(3)->getTimestamp());

        $found = array_column(app(MediaCleanupService::class)->leftOverFiles(), 'path');
        $this->assertSame([$orphanOld], $found);

        $this->artisan('pindo:clean-left-over-files')->expectsOutputToContain('1 left-over files')->assertSuccessful();
        Storage::disk('public')->assertExists($orphanOld); // listing never deletes

        $this->artisan('pindo:clean-left-over-files --delete --force')->assertSuccessful();
        Storage::disk('public')->assertMissing($orphanOld);
        Storage::disk('public')->assertExists([$used, $orphanNew]);
    }

    public function test_super_admin_removes_left_overs_from_the_control_center_and_it_is_audited(): void
    {
        $orphan = $this->file('materials/cohort_99/gone.pdf');
        touch(Storage::disk('public')->path($orphan), now()->subDays(3)->getTimestamp());

        $this->seedAccess();
        $admin = $this->superAdmin();
        $this->actingAs($admin);
        Filament::setCurrentPanel(Filament::getPanel('control'));

        Livewire::test(DatabaseBackups::class)->call('cleanLeftOvers');

        Storage::disk('public')->assertMissing($orphan);
        $this->assertDatabaseHas('admin_audit_logs', ['action' => 'storage.left_overs_removed', 'actor_id' => $admin->id]);
    }
}
