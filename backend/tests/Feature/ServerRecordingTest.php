<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\PlatformSettings;
use App\Services\Streaming\LiveKitTokenService;
use App\Services\Streaming\ServerRecordingService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Factory;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use RuntimeException;
use Tests\TestCase;

class ServerRecordingTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    private User $student;

    private ClassroomSession $session;

    private int $events = 0;

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'filesystems.disks.s3.key' => 'test-key',
            'filesystems.disks.s3.secret' => 'test-secret',
            'filesystems.disks.s3.region' => 'nbg1',
            'filesystems.disks.s3.endpoint' => 'https://nbg1.example-storage.test',
            'filesystems.disks.s3.bucket' => 'pindo-test',
            'filesystems.disks.s3.use_path_style_endpoint' => "\tfalse",
            'streaming.recording.template_url' => 'https://pindo.test/app/?recorder=1',
        ]);
        Storage::fake('s3');
        Http::fake([
            '*/twirp/livekit.Egress/StartRoomCompositeEgress' => Http::response(['egressId' => 'EG_1', 'status' => 'EGRESS_STARTING']),
            '*/twirp/livekit.Egress/StopEgress' => Http::response(['egressId' => 'EG_1', 'status' => 'EGRESS_ENDING']),
        ]);

        $this->teacher = User::create(['name' => 'T', 'email' => 't@example.com', 'password' => 'Password123!', 'role' => 'teacher']);
        $this->student = User::create(['name' => 'S', 'email' => 's@example.com', 'password' => 'Password123!', 'role' => 'student']);
        $cohort = StudyCohort::create(['teacher_id' => $this->teacher->id, 'name' => 'C', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        CohortMember::create([
            'cohort_id' => $cohort->id, 'student_id' => $this->student->id, 'status' => 'active',
            'library_access' => true, 'sessions_quota' => 4, 'sessions_attended' => 0, 'joined_at' => now()->subDay(),
        ]);
        $this->session = ClassroomSession::create([
            'session_id' => 'SES_REC', 'user_id' => $this->teacher->id, 'cohort_id' => $cohort->id, 'title' => 'حصة مسجلة',
            'status' => ClassroomSession::STATUS_ACTIVE, 'started_at' => now(), 'settings' => ['recording_enabled' => true],
        ]);
    }

    private function webhook(string $type, array $extra = []): void
    {
        app(LiveOpsService::class)->recordEvent([
            'id' => 'EV_' . ++$this->events,
            'event' => $type,
            'createdAt' => now()->timestamp,
            'room' => ['name' => 'SES_REC', 'numParticipants' => 1],
        ] + $extra);
    }

    private function teacherJoins(): void
    {
        $this->webhook('participant_joined', ['participant' => ['identity' => "teacher_{$this->teacher->id}", 'sid' => 'PA_T']]);
    }

    private function egressEnded(string $status, array $file): void
    {
        $this->webhook('egress_ended', ['egressInfo' => [
            'egressId' => 'EG_1', 'roomName' => 'SES_REC', 'status' => $status, 'fileResults' => $file ? [$file] : [],
        ]]);
    }

    private function recording(): SessionRecording
    {
        return SessionRecording::sole();
    }

    public function test_the_teacher_joining_starts_one_recording_into_the_bucket(): void
    {
        $this->teacherJoins();
        $this->teacherJoins();

        Http::assertSentCount(1);
        Http::assertSent(function (Request $request) {
            $output = $request['file_outputs'][0];

            return str_ends_with($request->url(), '/twirp/livekit.Egress/StartRoomCompositeEgress')
                && $request['room_name'] === 'SES_REC'
                && str_starts_with($request['custom_base_url'], 'https://pindo.test/app/?recorder=1&rtoken=')
                && $output['file_type'] === 'MP4'
                && $output['disable_manifest'] === true
                && $output['s3']['bucket'] === 'pindo-test'
                && $output['s3']['endpoint'] === 'https://nbg1.example-storage.test'
                && $output['s3']['force_path_style'] === false
                && $output['filepath'] === $this->recording()->video_storage_path;
        });

        $recording = $this->recording();
        $this->assertSame('EG_1', $recording->egress_id);
        $this->assertSame('recording', $recording->processing_status);
        $this->assertFalse((bool) $recording->is_published);
        $this->assertSame(0, SessionRecording::shownInLibrary()->count());
    }

    public function test_the_recorder_page_gets_a_hidden_token_that_cannot_publish_media(): void
    {
        $this->teacherJoins();

        $url = '';
        Http::assertSent(function (Request $request) use (&$url) {
            $url = $request['custom_base_url'];

            return true;
        });
        parse_str((string) parse_url($url, PHP_URL_QUERY), $query);
        $claims = app(LiveKitTokenService::class)->validateToken($query['rtoken']);

        $this->assertSame('recorder_' . $this->recording()->recording_code, $claims['sub']);
        $this->assertSame('SES_REC', $claims['video']['room']);
        $this->assertTrue($claims['video']['hidden']);
        $this->assertFalse($claims['video']['canPublish']);
        $this->assertTrue($claims['video']['canPublishData']);
    }

    public function test_a_student_joining_does_not_start_a_recording(): void
    {
        $this->webhook('participant_joined', ['participant' => ['identity' => "student_{$this->student->id}", 'sid' => 'PA_S']]);

        Http::assertNothingSent();
    }

    public function test_the_device_fallback_switch_keeps_recording_on_the_teachers_device(): void
    {
        app(PlatformSettings::class)->set(ServerRecordingService::DEVICE_SETTING, 1);

        $this->teacherJoins();

        Http::assertNothingSent();
        $this->assertSame(0, SessionRecording::count());
    }

    public function test_without_storage_keys_the_class_is_not_recorded_on_the_server(): void
    {
        config(['filesystems.disks.s3.key' => null]);

        $this->assertFalse(app(ServerRecordingService::class)->recordsOnServer($this->session));
    }

    public function test_the_room_token_tells_the_apps_who_records(): void
    {
        $token = $this->teacher->createToken('t')->plainTextToken;
        $this->withHeader('Authorization', "Bearer {$token}")
            ->postJson('/api/v1/sessions/SES_REC/token')
            ->assertOk()
            ->assertJsonPath('session.server_recording', true)
            ->assertJsonPath('session.recording_enabled', false);

        app(PlatformSettings::class)->set(ServerRecordingService::DEVICE_SETTING, 1);
        $this->withHeader('Authorization', "Bearer {$token}")
            ->postJson('/api/v1/sessions/SES_REC/token')
            ->assertJsonPath('session.server_recording', false)
            ->assertJsonPath('session.recording_enabled', true);
    }

    public function test_a_finished_recording_is_published_and_announced(): void
    {
        $this->teacherJoins();
        $path = $this->recording()->video_storage_path;
        Storage::disk('s3')->put($path, str_repeat('x', 2048));

        $this->egressEnded('EGRESS_COMPLETE', ['filename' => $path, 'size' => '2048', 'duration' => (string) (3600 * 1_000_000_000)]);
        $this->egressEnded('EGRESS_COMPLETE', ['filename' => $path, 'size' => '2048', 'duration' => '1']);

        $recording = $this->recording();
        $this->assertSame('ready', $recording->processing_status);
        $this->assertTrue((bool) $recording->is_published);
        $this->assertSame(3600, $recording->duration_seconds);
        $this->assertSame(2048, (int) $recording->file_size_bytes);
        $this->assertSame('video/mp4', $recording->mime_type);
        $this->assertSame('saved', $this->session->fresh()->recording_status);
        $this->assertSame(1, SessionRecording::shownInLibrary()->count());
        $this->assertSame(1, AppNotification::where('user_id', $this->student->id)->where('type', AppNotification::TYPE_RECORDING_READY)->count());
    }

    public function test_a_recording_missing_from_the_bucket_is_not_published(): void
    {
        $this->teacherJoins();

        $this->egressEnded('EGRESS_COMPLETE', ['filename' => $this->recording()->video_storage_path, 'size' => '2048', 'duration' => '1000000000']);

        $this->assertSame('failed', $this->recording()->processing_status);
        $this->assertFalse((bool) $this->recording()->is_published);
    }

    public function test_a_failed_recording_stays_out_of_the_library(): void
    {
        $this->teacherJoins();

        $this->egressEnded('EGRESS_FAILED', []);

        $this->assertSame('failed', $this->recording()->processing_status);
        $this->assertSame(0, SessionRecording::shownInLibrary()->count());
        $this->assertSame(0, AppNotification::count());
    }

    public function test_ending_the_class_stops_the_recording(): void
    {
        $this->teacherJoins();

        $this->session->fresh()->end();

        Http::assertSent(fn (Request $request) => str_ends_with($request->url(), '/twirp/livekit.Egress/StopEgress')
            && $request['egress_id'] === 'EG_1');
        $this->assertSame('EGRESS_ENDING', $this->recording()->egress_status);
    }

    public function test_a_refused_start_leaves_no_empty_recording(): void
    {
        Http::swap(new Factory);
        Http::fake(['*' => Http::response(['code' => 'resource_exhausted', 'msg' => 'egress limit'], 429)]);

        try {
            app(ServerRecordingService::class)->start($this->session);
            $this->fail('The refusal should reach the queued job so it can try again.');
        } catch (RuntimeException) {
        }

        $this->assertSame(0, SessionRecording::count());
    }
}
