<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class EducationalLibraryTest extends TestCase
{
    use RefreshDatabase;

    protected User $teacher;
    protected string $teacherToken;
    protected User $teacher2;
    protected string $teacher2Token;
    protected User $student;
    protected string $studentToken;
    protected StudyCohort $cohort;
    protected ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();

        $this->teacher = User::where('email', 'teacher.demo@pindofuture.com')->first();
        $this->teacherToken = $this->teacher->createToken('TeacherDevice')->plainTextToken;

        $teacherRole = Role::firstOrCreate(['name' => Role::TEACHER], ['label' => 'Teacher']);
        $this->teacher2 = User::create([
            'name' => 'Teacher Two',
            'email' => 'teacher2.demo@pindofuture.com',
            'password' => bcrypt('password'),
            'role' => Role::TEACHER,
            'teacher_id' => 'TEA-99999',
        ]);
        $this->teacher2->roles()->attach($teacherRole);
        $this->teacher2Token = $this->teacher2->createToken('Teacher2Device')->plainTextToken;

        $this->student = User::where('email', 'student.demo@pindofuture.com')->first();
        $this->studentToken = $this->student->createToken('StudentDevice')->plainTextToken;

        $this->cohort = StudyCohort::create([
            'cohort_code' => 'COH-LIB-1',
            'teacher_id' => $this->teacher->id,
            'name' => 'BAC Math 2026 Elite',
            'subject' => 'Mathématiques',
            'academic_level' => '3AS',
            'stream' => 'Mathématiques',
            'max_students' => 50,
            'monthly_price' => 3000,
            'is_active' => true,
        ]);

        $this->session = $this->teacher->classroomSessions()->create([
            'title' => 'Complex Numbers Chapter 1',
            'cohort_id' => $this->cohort->id,
            'status' => ClassroomSession::STATUS_ENDED,
        ]);
    }

    /**
     * Test teacher can publish recording and educational material.
     */
    public function test_teacher_can_publish_recording_and_material(): void
    {
        // 1. Publish recording
        $recResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/cohorts/{$this->cohort->id}/recordings", [
                'classroom_session_id' => $this->session->id,
                'title' => 'Complex Numbers Lecture Recording',
                'description' => 'Complete breakdown of trigonometric and exponential forms.',
                'video_storage_path' => 'recordings/SES_COMPLEX_01.mp4',
                'duration_seconds' => 3600,
            ]);

        $recResponse->assertStatus(201)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('recording.title', 'Complex Numbers Lecture Recording');

        $recordingId = $recResponse->json('recording.id');

        // 2. Publish material
        $matResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->postJson("/api/v1/teacher/cohorts/{$this->cohort->id}/materials", [
                'title' => 'Summary Cheatsheet PDF',
                'description' => 'All laws of complex numbers for Baccalaureate.',
                'file_path' => 'materials/math_bac_cheatsheet.pdf',
                'file_type' => 'pdf',
                'file_size_bytes' => 1024000,
            ]);

        $matResponse->assertStatus(201)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('material.title', 'Summary Cheatsheet PDF');

        // 3. List recordings and materials as teacher
        $listRecResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson("/api/v1/teacher/cohorts/{$this->cohort->id}/recordings");

        $listRecResponse->assertStatus(200)
            ->assertJsonCount(1, 'recordings');

        $listMatResponse = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson("/api/v1/teacher/cohorts/{$this->cohort->id}/materials");

        $listMatResponse->assertStatus(200)
            ->assertJsonCount(1, 'materials');
    }

    /**
     * Test teacher cannot publish to another teacher's cohort.
     */
    public function test_teacher_cannot_publish_to_another_teachers_cohort(): void
    {
        $response = $this->withHeader('Authorization', 'Bearer ' . $this->teacher2Token)
            ->postJson("/api/v1/teacher/cohorts/{$this->cohort->id}/recordings", [
                'classroom_session_id' => $this->session->id,
                'title' => 'Unauthorized Recording',
                'video_storage_path' => 'recordings/unauth.mp4',
            ]);

        $response->assertStatus(404);
    }

    /**
     * Test student library access gate: unsubscribed vs subscribed.
     */
    public function test_student_library_access_gate_and_watermark_streaming(): void
    {
        // Teacher publishes a recording and a material
        $rec = \App\Models\SessionRecording::create([
            'classroom_session_id' => $this->session->id,
            'cohort_id' => $this->cohort->id,
            'teacher_id' => $this->teacher->id,
            'title' => 'Integrals and Primitives Lecture',
            'video_storage_path' => 'recordings/integrals.mp4',
            'duration_seconds' => 4200,
            'is_published' => true,
        ]);

        $mat = \App\Models\CohortMaterial::create([
            'cohort_id' => $this->cohort->id,
            'teacher_id' => $this->teacher->id,
            'title' => 'Integration Exercises with Corrections',
            'file_path' => 'materials/integrals_exercises.pdf',
            'file_type' => 'pdf',
            'file_size_bytes' => 500000,
            'is_published' => true,
        ]);

        // 1. Unsubscribed student views library overview
        $overviewResponse = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library");

        $overviewResponse->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('is_subscribed', false)
            ->assertJsonPath('requires_subscription', true);

        // 2. Unsubscribed student attempts to stream recording => 403 Forbidden
        $streamForbidden = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->getJson("/api/v1/student/recordings/{$rec->id}/stream");

        $streamForbidden->assertStatus(403)
            ->assertJsonPath('status', 'error')
            ->assertJsonPath('requires_subscription', true);

        // 3. Unsubscribed student attempts to download material => 403 Forbidden
        $downloadForbidden = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->getJson("/api/v1/student/materials/{$mat->id}/access");

        $downloadForbidden->assertStatus(403)
            ->assertJsonPath('status', 'error')
            ->assertJsonPath('requires_subscription', true);

        // 4. Enroll student in cohort as active member
        CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        // 5. Now student streams recording => 200 OK with signed URL and dynamic watermark
        $streamResponse = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->getJson("/api/v1/student/recordings/{$rec->id}/stream");

        $streamResponse->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonStructure(['stream_url', 'expires_at', 'watermark']);

        $watermark = $streamResponse->json('watermark.watermark_text');
        $this->assertStringContainsString($this->student->name, $watermark);

        // 6. Student downloads material => 200 OK with signed URL
        $downloadResponse = $this->withHeader('Authorization', 'Bearer ' . $this->studentToken)
            ->getJson("/api/v1/student/materials/{$mat->id}/access");

        $downloadResponse->assertStatus(200)
            ->assertJsonPath('status', 'success')
            ->assertJsonStructure(['download_url', 'expires_at']);
    }

    public function test_teacher_can_upload_session_recording_stream_via_signed_url_and_delete(): void
    {
        \Illuminate\Support\Facades\Storage::fake('public');

        CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        $fakeVideoBytes = 'FAKE_WEBM_VIDEO_STREAM_DATA_0123456789';
        $uploadFile = \Illuminate\Http\UploadedFile::fake()->createWithContent('lecture.webm', $fakeVideoBytes);

        $uploadRes = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->post("/api/v1/teacher/sessions/{$this->session->session_id}/recordings/upload", [
                'video_file' => $uploadFile,
                'title' => 'تسجيل الدرس الخامس المباشر',
                'cohort_id' => $this->cohort->id,
                'duration_seconds' => 185,
                'save_mode' => 'live_capture',
            ]);

        $uploadRes->assertStatus(201)
            ->assertJsonPath('status', 'success')
            ->assertJsonPath('recording.save_mode', 'live_capture')
            ->assertJsonStructure(['stream_url', 'recording' => ['id', 'recording_code', 'video_storage_path']]);

        $recordingId = $uploadRes->json('recording.id');
        $storedPath = $uploadRes->json('recording.video_storage_path');
        \Illuminate\Support\Facades\Storage::disk('public')->assertExists($storedPath);

        // Teacher archive endpoint lists saved recordings + storage info
        $archiveRes = $this->withHeader('Authorization', 'Bearer ' . $this->teacherToken)
            ->getJson('/api/v1/teacher/recordings');
        $archiveRes->assertStatus(200)
            ->assertJsonCount(1, 'recordings')
            ->assertJsonStructure(['storage_info' => ['disk', 'root_path']]);

        // Enrolled student requests signed stream URL
        $studentStreamMeta = $this->actingAs($this->student)
            ->getJson("/api/v1/student/recordings/{$recordingId}/stream")
            ->assertStatus(200);

        $signedUrl = $studentStreamMeta->json('stream_url');
        $parsedQuery = parse_url($signedUrl, PHP_URL_PATH) . '?' . parse_url($signedUrl, PHP_URL_QUERY);

        // Stream signed endpoint supports normal 200 and HTTP 206 partial content Range requests
        $this->get($parsedQuery)
            ->assertStatus(200)
            ->assertHeader('Accept-Ranges', 'bytes');

        $this->withHeaders(['Range' => 'bytes=0-9'])
            ->get($parsedQuery)
            ->assertStatus(206)
            ->assertHeader('Content-Range', 'bytes 0-9/' . strlen($fakeVideoBytes));

        // Tampered signature must return 403
        $this->get(preg_replace('/sig=[^&]+/', 'sig=tampered', $parsedQuery))
            ->assertStatus(403);

        // Deleting recording also cleans up physical video file on disk
        $this->actingAs($this->teacher)
            ->deleteJson("/api/v1/teacher/recordings/{$recordingId}")
            ->assertStatus(200);

        \Illuminate\Support\Facades\Storage::disk('public')->assertMissing($storedPath);
    }

    public function test_live_only_student_blocked_from_library_while_library_subscriber_gets_immediate_access_and_real_materials(): void
    {
        \Illuminate\Support\Facades\Storage::fake('public');

        // Enroll student in live_only mode (library_access = false)
        $membership = CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'live_access' => true,
            'library_access' => false,
            'joined_at' => now(),
        ]);

        // Warm student dashboard cache before upload
        $this->actingAs($this->student)->getJson('/api/v1/student/dashboard')->assertStatus(200);

        // Teacher uploads a live recording
        $videoFile = \Illuminate\Http\UploadedFile::fake()->create('lesson.mp4', 100, 'video/mp4');
        $uploadRec = $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/sessions/{$this->session->session_id}/recordings/upload", [
                'video_file' => $videoFile,
                'title' => 'حصة مسجلة فورية',
                'cohort_id' => $this->cohort->id,
                'duration_seconds' => 120,
                'save_mode' => 'live_capture',
            ]);
        $uploadRec->assertStatus(201);
        $recId = $uploadRec->json('recording.id');

        // Teacher uploads a real PDF material
        $pdfFile = \Illuminate\Http\UploadedFile::fake()->createWithContent('summary.pdf', '%PDF-1.4 fake summary');
        $uploadMat = $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/cohorts/{$this->cohort->id}/materials/upload", [
                'file' => $pdfFile,
                'title' => 'ملخص الأعداد المركبة PDF',
                'file_type' => 'pdf',
            ]);
        $uploadMat->assertStatus(201);
        $matId = $uploadMat->json('material.id');

        // live_only student gets 403 requires_library_upgrade
        $this->actingAs($this->student)
            ->getJson("/api/v1/student/recordings/{$recId}/stream")
            ->assertStatus(403)
            ->assertJsonPath('requires_library_upgrade', true);

        // Upgrade student to include library_access = true
        $membership->update(['library_access' => true]);

        // Student dashboard immediately reflects new recording (cache invalidated on upload!)
        $dash = $this->actingAs($this->student)
            ->getJson('/api/v1/student/dashboard')
            ->assertStatus(200);
        $dash->assertJsonPath('data.subscriptions.library_access', true);
        $dash->assertJsonPath('data.recent_recordings.0.id', $recId);
        $dash->assertJsonPath('data.recent_recordings.0.is_accessible', true);

        // Real cohort sessions endpoint returns linked recording_id
        $this->actingAs($this->student)
            ->getJson("/api/v1/student/cohorts/{$this->cohort->id}/sessions")
            ->assertStatus(200)
            ->assertJsonPath('has_library_access', true)
            ->assertJsonPath('sessions.0.recording_id', $recId);

        // Material access returns real local signed URL (NOT cdn.pindofuture.com) and streams inline
        $matAccess = $this->actingAs($this->student)
            ->getJson("/api/v1/student/materials/{$matId}/access")
            ->assertStatus(200);
        $matUrl = $matAccess->json('download_url');
        $this->assertStringContainsString('/api/v1/media/materials/', $matUrl);
        $matQuery = parse_url($matUrl, PHP_URL_PATH) . '?' . parse_url($matUrl, PHP_URL_QUERY);
        $this->get($matQuery)->assertStatus(200);
    }

    public function test_teacher_can_edit_recording_and_material_publish_state_and_manual_lib_upload_is_ended_session(): void
    {
        \Illuminate\Support\Facades\Storage::fake('public');

        CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'live_access' => true,
            'library_access' => true,
            'joined_at' => now(),
        ]);

        // Manual upload via LIB_* key as draft (is_published = 0)
        $videoFile = \Illuminate\Http\UploadedFile::fake()->create('manual_lesson.webm', 64, 'video/webm');
        $manualKey = "LIB_{$this->cohort->id}_999999";

        $uploadRes = $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/sessions/{$manualKey}/recordings/upload", [
                'video_file' => $videoFile,
                'title' => 'تسجيل أولي غير منشور',
                'cohort_id' => $this->cohort->id,
                'save_mode' => 'uploaded_file',
                'is_published' => 0,
            ]);

        $uploadRes->assertStatus(201);
        $recordingId = $uploadRes->json('recording.id');

        // Synthetic LIB_* session MUST NOT appear as active live session
        $syntheticSession = ClassroomSession::where('session_id', $manualKey)->firstOrFail();
        $this->assertEquals(ClassroomSession::STATUS_ENDED, $syntheticSession->status);

        // Another teacher cannot update this recording
        $this->actingAs($this->teacher2)
            ->putJson("/api/v1/teacher/recordings/{$recordingId}", [
                'title' => 'تعديل غير مصرح',
            ])
            ->assertStatus(404);

        // Draft recording is NOT listed in student library yet
        $this->actingAs($this->student)
            ->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library")
            ->assertStatus(200)
            ->assertJsonCount(0, 'recordings');

        // Teacher edits title, description, and publishes recording
        $updateRes = $this->actingAs($this->teacher)
            ->putJson("/api/v1/teacher/recordings/{$recordingId}", [
                'title' => 'درس الفيزياء النووية الكامل (معدّل)',
                'description' => 'نسخة منقحة بجودة 4K',
                'is_published' => true,
            ]);

        $updateRes->assertStatus(200)
            ->assertJsonPath('recording.title', 'درس الفيزياء النووية الكامل (معدّل)')
            ->assertJsonPath('recording.is_published', true);

        // Now student sees updated recording immediately in cohort library & dashboard
        $this->actingAs($this->student)
            ->getJson("/api/v1/student/cohorts/{$this->cohort->id}/library")
            ->assertStatus(200)
            ->assertJsonCount(1, 'recordings')
            ->assertJsonPath('recordings.0.title', 'درس الفيزياء النووية الكامل (معدّل)');

        // Teacher uploads and edits a material
        $pdfFile = \Illuminate\Http\UploadedFile::fake()->createWithContent('notes.pdf', '%PDF-1.4 notes');
        $matUpload = $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/cohorts/{$this->cohort->id}/materials/upload", [
                'file' => $pdfFile,
                'title' => 'ملخص مؤقت',
                'file_type' => 'summary',
            ])
            ->assertStatus(201);
        $matId = $matUpload->json('material.id');

        $this->actingAs($this->teacher)
            ->patchJson("/api/v1/teacher/materials/{$matId}", [
                'title' => 'سلسلة تمارين محلولة',
                'file_type' => 'exercise',
                'is_published' => false,
            ])
            ->assertStatus(200)
            ->assertJsonPath('material.title', 'سلسلة تمارين محلولة')
            ->assertJsonPath('material.file_type', 'exercise')
            ->assertJsonPath('material.is_published', false);

        // Combined allTeacherRecordings returns both recordings and materials
        $this->actingAs($this->teacher)
            ->getJson('/api/v1/teacher/recordings')
            ->assertStatus(200)
            ->assertJsonCount(1, 'recordings')
            ->assertJsonCount(1, 'materials');
    }

    public function test_resumable_chunked_upload_streams_chunks_for_5h_multi_gb_recordings_and_tracks_storage(): void
    {
        \Illuminate\Support\Facades\Storage::fake('local');
        \Illuminate\Support\Facades\Storage::fake('public');

        CohortMember::create([
            'cohort_id' => $this->cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'live_access' => true,
            'library_access' => true,
            'joined_at' => now(),
        ]);

        // 1. Initialize 3-chunk resumable upload (simulating 5-hour marathon session = 18000s)
        $part0Data = str_repeat('AAAA', 256); // 1024 bytes
        $part1Data = str_repeat('BBBB', 256); // 1024 bytes
        $part2Data = str_repeat('CCCC', 128); // 512 bytes
        $totalBytes = strlen($part0Data) + strlen($part1Data) + strlen($part2Data);

        $initRes = $this->actingAs($this->teacher)
            ->postJson('/api/v1/teacher/recordings/uploads/init', [
                'session_id' => $this->session->session_id,
                'cohort_id' => $this->cohort->id,
                'title' => 'مراجعة شاملة 5 ساعات',
                'description' => 'بث 1080p لمدة 5 ساعات متواصلة',
                'filename' => 'marathon_5h.mp4',
                'mime_type' => 'video/mp4',
                'total_size_bytes' => $totalBytes,
                'total_chunks' => 3,
                'duration_seconds' => 18000,
                'save_mode' => 'live_capture',
                'is_published' => true,
            ])
            ->assertStatus(201)
            ->assertJsonPath('status', 'success');

        $uploadId = $initRes->json('upload_id');
        $this->assertNotEmpty($uploadId);

        // 2. Unauthorized teacher cannot upload chunk to teacher 1's upload session
        $this->actingAs($this->teacher2)
            ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                'chunk_index' => 0,
                'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent('p0.bin', $part0Data),
            ])
            ->assertStatus(404);

        // 3. Upload chunks 0 and 1, then verify complete detects missing chunk 2
        $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                'chunk_index' => 0,
                'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent('p0.bin', $part0Data),
            ])
            ->assertStatus(200);

        $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                'chunk_index' => 1,
                'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent('p1.bin', $part1Data),
            ])
            ->assertStatus(200);

        $this->actingAs($this->teacher)
            ->postJson("/api/v1/teacher/recordings/uploads/{$uploadId}/complete")
            ->assertStatus(422)
            ->assertJsonPath('missing_chunks.0', 2);

        // 4. Upload missing chunk 2 and complete assembly
        $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                'chunk_index' => 2,
                'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent('p2.bin', $part2Data),
            ])
            ->assertStatus(200);

        $completeRes = $this->actingAs($this->teacher)
            ->postJson("/api/v1/teacher/recordings/uploads/{$uploadId}/complete")
            ->assertStatus(201)
            ->assertJsonPath('recording.file_size_bytes', $totalBytes)
            ->assertJsonPath('recording.duration_seconds', 18000);

        $storedPath = $completeRes->json('recording.video_storage_path');
        \Illuminate\Support\Facades\Storage::disk('public')->assertExists($storedPath);
        $this->assertEquals(
            $part0Data . $part1Data . $part2Data,
            \Illuminate\Support\Facades\Storage::disk('public')->get($storedPath)
        );

        // 5. Teacher can also schedule a 5-hour (300-min) session cleanly
        $this->actingAs($this->teacher)
            ->postJson("/api/v1/teacher/cohorts/{$this->cohort->id}/sessions", [
                'title' => 'حصة 5 ساعات مكثفة',
                'duration_minutes' => 300,
                'record_session' => true,
            ])
            ->assertStatus(201);

        // 6. All teacher recordings reports storage metrics and chunk support
        $this->actingAs($this->teacher)
            ->getJson('/api/v1/teacher/recordings')
            ->assertStatus(200)
            ->assertJsonPath('storage_info.supports_resumable_chunks', true)
            ->assertJsonPath('storage_info.total_size_bytes', $totalBytes);
    }

    /**
     * Regression: the app counted chunks at 4 MB while the server answered 8 MB, so it sent half
     * the announced parts and "complete" failed with 422 for every recording over 4 MB.
     */
    public function test_chunk_size_returned_by_init_always_matches_the_announced_chunk_count(): void
    {
        \Illuminate\Support\Facades\Storage::fake('local');
        \Illuminate\Support\Facades\Storage::fake('public');
        $video = random_bytes(10000);

        $upload = function (array $init) use ($video) {
            $res = $this->actingAs($this->teacher)
                ->postJson('/api/v1/teacher/recordings/uploads/init', $init + [
                    'session_id' => $this->session->session_id,
                    'cohort_id' => $this->cohort->id,
                    'title' => 'حصة مسجلة',
                    'filename' => 'live.webm',
                    'mime_type' => 'video/webm',
                    'total_size_bytes' => strlen($video),
                ])
                ->assertStatus(201);
            $uploadId = $res->json('upload_id');
            $chunkSize = (int) $res->json('chunk_size_bytes');
            // Exactly what the app does: slice by the size the server returned.
            $parts = str_split($video, $chunkSize);
            $this->assertCount((int) $res->json('total_chunks'), $parts);
            foreach ($parts as $i => $part) {
                $this->actingAs($this->teacher)
                    ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                        'chunk_index' => $i,
                        'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent("p{$i}.bin", $part),
                    ])
                    ->assertStatus(200);
            }
            $done = $this->actingAs($this->teacher)
                ->postJson("/api/v1/teacher/recordings/uploads/{$uploadId}/complete")
                ->assertStatus(201)
                ->assertJsonPath('recording.file_size_bytes', strlen($video));
            $this->assertSame($video, \Illuminate\Support\Facades\Storage::disk('public')->get($done->json('recording.video_storage_path')));
        };

        // Installed apps: count computed with their own chunk size (here 4000 bytes -> 3 parts).
        $upload(['total_chunks' => 3]);
        // Updated apps: name the chunk size; the server derives the count.
        $upload(['total_chunks' => 1, 'chunk_size_bytes' => 4096]);
    }

    public function test_complete_rejects_parts_that_do_not_add_up_to_the_video_size(): void
    {
        \Illuminate\Support\Facades\Storage::fake('local');
        \Illuminate\Support\Facades\Storage::fake('public');

        $uploadId = $this->actingAs($this->teacher)
            ->postJson('/api/v1/teacher/recordings/uploads/init', [
                'session_id' => $this->session->session_id,
                'title' => 'حصة',
                'filename' => 'live.webm',
                'total_size_bytes' => 2000,
                'total_chunks' => 1, // an older app: it does not tell the size of its parts
            ])
            ->assertStatus(201)
            ->json('upload_id');

        $this->actingAs($this->teacher)
            ->post("/api/v1/teacher/recordings/uploads/{$uploadId}/chunk", [
                'chunk_index' => 0,
                'chunk_file' => \Illuminate\Http\UploadedFile::fake()->createWithContent('p0.bin', str_repeat('x', 1500)),
            ])
            ->assertStatus(200);

        $this->actingAs($this->teacher)
            ->postJson("/api/v1/teacher/recordings/uploads/{$uploadId}/complete")
            ->assertStatus(422)
            ->assertJsonPath('expected_bytes', 2000)
            ->assertJsonPath('received_bytes', 1500);
    }
}
