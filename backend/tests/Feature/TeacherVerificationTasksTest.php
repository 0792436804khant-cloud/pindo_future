<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\TeacherVerification;
use App\Models\User;
use App\Services\Admin\TeacherReviewService;
use App\Services\Teachers\TeacherVerificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Tests\Feature\Control\ControlTestHelpers;
use Tests\TestCase;

/** The verification tasks in the teacher's account: phone and identity card, the rest is a choice. */
class TeacherVerificationTasksTest extends TestCase
{
    use ControlTestHelpers;
    use RefreshDatabase;

    private User $teacher;

    private User $admin;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        $this->seedAccess();
        $this->admin = $this->superAdmin();
        $this->teacher = $this->makeUser('teacher', ['phone' => null, 'verification_status' => 'unverified', 'is_verified' => false]);
    }

    private function sendDocument(string $slot, string $type, ?UploadedFile $file = null)
    {
        return $this->actingAs($this->teacher->fresh(), 'sanctum')->post("/api/v1/teacher/verification/documents/{$slot}",
            ['type' => $type, 'document' => $file ?? UploadedFile::fake()->image('card.jpg')], ['Accept' => 'application/json']);
    }

    private function savePhone(string $phone = '0550123456')
    {
        return $this->actingAs($this->teacher->fresh(), 'sanctum')->patchJson('/api/v1/teacher/verification/details', ['phone' => $phone]);
    }

    /** @return array<string, bool> */
    private function done(array $data): array
    {
        return array_column($data['tasks'], 'done', 'key');
    }

    public function test_only_the_phone_and_the_identity_card_are_required(): void
    {
        $data = $this->actingAs($this->teacher, 'sanctum')->getJson('/api/v1/teacher/verification/tasks')->assertOk()->json('data');

        $this->assertSame('unverified', $data['status']);
        $this->assertSame(['phone', 'id_document'], array_column(array_filter($data['tasks'], fn ($t) => $t['required']), 'key'));
        $this->assertNotContains(true, $this->done($data));
        $this->assertContains('private_tutor', array_column($data['options']['kinds'], 'key'));
        $this->assertContains('other', array_column($data['options']['kinds'], 'key'));
    }

    public function test_the_file_goes_to_the_administration_once_both_are_there(): void
    {
        $this->assertSame('unverified', $this->savePhone('0550 12 34 56')->assertOk()->json('data.status'));
        $this->assertSame('0550123456', $this->teacher->fresh()->phone);
        $this->assertSame(0, AppNotification::where('type', 'teacher_review_requested')->count());

        $data = $this->sendDocument('id', 'national_id')->assertOk()->json('data');
        $this->assertSame('pending', $data['status']);
        $this->assertStringNotContainsString('institution_ids', json_encode($data));
        $this->assertSame(1, AppNotification::where('type', 'teacher_review_requested')->where('user_id', $this->admin->id)->count());

        // Adding the optional parts later does not send the file a second time.
        $this->sendDocument('proof', 'diploma')->assertOk();
        $this->actingAs($this->teacher, 'sanctum')->patchJson('/api/v1/teacher/verification/details', ['kind' => 'university_student'])->assertOk()
            ->assertJsonPath('data.kind_label', 'طالب جامعي');
        $this->assertSame(1, AppNotification::where('type', 'teacher_review_requested')->count());
    }

    public function test_wrong_input_is_refused_with_a_clear_message(): void
    {
        foreach (['12', '0550', 'abc', '+0550123456'] as $phone) {
            $this->savePhone($phone)->assertStatus(422)->assertJsonValidationErrors('phone');
        }
        foreach (['0661234567', '021123456', '+33612345678', '٠٥٥٠١٢٣٤٥٦'] as $phone) {
            $this->savePhone($phone)->assertOk();
        }
        $this->sendDocument('id', 'diploma')->assertStatus(422);
        $this->sendDocument('id', 'passport', UploadedFile::fake()->create('card.exe', 10))->assertStatus(422);
        $this->actingAs($this->teacher, 'sanctum')->patchJson('/api/v1/teacher/verification/details', ['kind' => 'other'])
            ->assertStatus(422)->assertJsonValidationErrors('kind_details');
        $this->actingAs($this->teacher, 'sanctum')->patchJson('/api/v1/teacher/verification/details', ['kind' => 'king'])->assertStatus(422);
    }

    public function test_rejected_teacher_corrects_and_verified_teacher_keeps_the_card(): void
    {
        $this->savePhone();
        $this->sendDocument('id', 'national_id');
        $old = TeacherVerification::sole()->id_document_path;
        app(TeacherReviewService::class)->reject($this->teacher->fresh(), 'صورة البطاقة غير واضحة.', $this->admin);
        $this->actingAs($this->teacher->fresh(), 'sanctum')->getJson('/api/v1/teacher/verification/tasks')
            ->assertJsonPath('data.status', 'rejected')->assertJsonPath('data.rejection_reason', 'صورة البطاقة غير واضحة.');

        $this->sendDocument('id', 'passport')->assertOk()->assertJsonPath('data.status', 'pending');
        Storage::disk('public')->assertMissing($old);
        $current = TeacherVerification::sole()->id_document_path;
        Storage::disk('public')->assertExists($current);

        app(TeacherReviewService::class)->approve($this->teacher->fresh(), $this->admin);
        $this->sendDocument('id', 'passport')->assertStatus(422);
        $this->sendDocument('proof', 'cv')->assertOk()->assertJsonPath('data.status', 'verified');
        $this->assertCount(2, Storage::disk('public')->allFiles(TeacherVerificationService::FOLDER));
        $this->actingAs($this->teacher->fresh(), 'sanctum')->deleteJson('/api/v1/teacher/verification/documents/proof')->assertOk();
        $this->assertSame([$current], Storage::disk('public')->allFiles(TeacherVerificationService::FOLDER));
    }

    public function test_documents_open_only_with_a_signed_link_and_leave_with_the_account(): void
    {
        $this->sendDocument('id', 'national_id')->assertOk();
        $this->get("/api/v1/media/teacher-documents/{$this->teacher->id}/id")->assertForbidden();
        $url = app(TeacherVerificationService::class)->documentUrl($this->teacher->fresh(), 'id');
        $this->get($url)->assertOk()->assertHeader('Content-Type', 'image/jpeg');
        $this->get(str_replace('/id?', '/proof?', $url))->assertForbidden();

        $this->teacher->fresh()->delete();
        $this->assertSame([], Storage::disk('public')->allFiles(TeacherVerificationService::FOLDER));
    }

    public function test_only_teachers_have_these_tasks(): void
    {
        $this->getJson('/api/v1/teacher/verification/tasks')->assertUnauthorized();
        $this->actingAs($this->makeUser('student'), 'sanctum')->getJson('/api/v1/teacher/verification/tasks')->assertForbidden();
    }
}
