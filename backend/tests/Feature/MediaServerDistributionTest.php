<?php

namespace Tests\Feature;

use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\LiveAlert;
use App\Models\MediaServer;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use App\Services\Streaming\LiveKitTokenService;
use App\Services\Streaming\MediaServerAllocator;
use App\Services\Streaming\ServerRecordingService;
use App\Services\Streaming\SpeakingModeService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Tests\TestCase;

/** Live classes spread themselves over our media servers when they are opened. */
class MediaServerDistributionTest extends TestCase
{
    use RefreshDatabase;

    /** Hosts that do not answer. */
    private array $stopped = [];

    private int $people = 0;

    protected function setUp(): void
    {
        parent::setUp();
        config([
            'streaming.livekit.url' => 'wss://default.test',
            'streaming.livekit.api_key' => 'APIdefault',
            'streaming.livekit.api_secret' => str_repeat('d', 40),
        ]);
        Http::fake(function (Request $request) {
            if (in_array(parse_url($request->url(), PHP_URL_HOST), $this->stopped, true)) {
                throw new ConnectionException('Connection refused');
            }

            return Http::response(str_ends_with($request->url(), 'ListRooms') ? ['rooms' => [['name' => 'x', 'numParticipants' => 7]]] : []);
        });
    }

    public function test_classes_fill_the_servers_in_use_before_taking_an_empty_one(): void
    {
        $one = $this->server(1);
        $two = $this->server(2);

        $big = $this->liveClass(100);
        $middle = $this->liveClass(50);
        $small = $this->liveClass(12);

        $this->assertSame('wss://live1.test', $this->open($big));
        $this->assertSame('wss://live2.test', $this->open($middle));
        $this->assertSame('wss://live1.test', $this->open($small)); // 30 free fits closer than 80

        $load = app(MediaServerAllocator::class)->load();
        $this->assertSame(112, $load[$one->id]);
        $this->assertSame(50, $load[$two->id]);
    }

    public function test_the_whole_class_gets_the_same_server_and_a_pass_signed_with_its_key(): void
    {
        $this->server(1);
        $this->server(2);
        $class = $this->liveClass(20);
        $student = User::where('role', 'student')->firstOrFail();

        $teacher = $this->pass($class, $class->teacher);
        $pupil = $this->pass($class, $student);

        $this->assertSame('wss://live1.test', $teacher['server_url']);
        $this->assertSame('wss://live1.test', $pupil['server_url']);
        $claims = (new LiveKitTokenService('APIlive1', $this->secret(1), 'wss://live1.test'))->validateToken($pupil['token']);
        $this->assertSame('APIlive1', $claims['iss']);
        $this->assertFalse($claims['video']['canPublish']);
        $this->postJson("/api/v1/sessions/{$class->session_id}/token/verify", ['token' => $pupil['token']])->assertOk();
    }

    public function test_starting_the_class_already_chooses_its_server(): void
    {
        $one = $this->server(1);
        $class = $this->liveClass(20, ['status' => ClassroomSession::STATUS_SCHEDULED, 'started_at' => null]);

        $this->actingAs($class->teacher, 'sanctum')->postJson("/api/v1/teacher/sessions/{$class->session_id}/start")->assertOk();

        $class->refresh();
        $this->assertSame($one->id, $class->media_server_id);
        $this->assertSame(20, $class->media_seats);
    }

    public function test_places_come_back_when_the_class_ends(): void
    {
        $one = $this->server(1);
        $class = $this->liveClass(100);
        $this->open($class);
        $class->refresh()->end();

        $this->assertSame(0, $class->fresh()->media_seats);
        $this->assertSame($one->id, $class->fresh()->media_server_id); // late webhooks still find it
        $this->assertSame('wss://live1.test', $this->open($this->liveClass(120)));
        $this->assertDatabaseMissing('live_alerts', ['type' => LiveAlert::SERVERS_FULL]);
    }

    public function test_a_class_left_open_by_its_teacher_does_not_keep_its_places_for_ever(): void
    {
        $this->server(1);
        $class = $this->liveClass(100);
        $this->open($class);

        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
        $this->assertSame(100, $class->fresh()->media_seats);

        $this->travel(4)->hours();
        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
        $this->assertSame(0, $class->fresh()->media_seats);
    }

    public function test_only_students_who_can_enter_hold_a_place(): void
    {
        $class = $this->liveClass(5);
        $members = CohortMember::where('cohort_id', $class->cohort_id)->orderBy('id')->get();
        $members[0]->update(['status' => 'cancelled']);
        $members[1]->update(['live_access' => false]);
        $members[2]->update(['ends_at' => now()->subDay()]);

        $this->assertSame(2, app(MediaServerAllocator::class)->seatsFor($class));
    }

    public function test_a_class_is_never_refused_when_the_servers_are_full(): void
    {
        $this->server(1, 60);
        $this->server(2, 80);
        $class = $this->liveClass(100);

        $this->assertSame('wss://live2.test', $this->open($class));
        $this->assertSame(1, LiveAlert::open()->where('type', LiveAlert::SERVERS_FULL)->count());

        $class->refresh()->end();
        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
        $this->assertSame(0, LiveAlert::open()->where('type', LiveAlert::SERVERS_FULL)->count());
    }

    public function test_a_class_moves_to_another_server_when_its_own_stops(): void
    {
        $one = $this->server(1);
        $two = $this->server(2);
        $class = $this->liveClass(20);
        $student = User::where('role', 'student')->firstOrFail();
        $this->open($class);
        $this->webhook($class, 1, 'participant_joined', "student_{$student->id}", 'PA_1');

        // The apps repair their own connection for a while: nobody is moved during that time.
        $this->stopped = ['live1.test'];
        $this->travel(10)->seconds();
        $this->assertSame('wss://live1.test', $this->open($class));

        foreach ([10, 10, 15] as $seconds) {
            $this->travel($seconds)->seconds();
            $address = $this->open($class);
        }
        $this->assertSame('wss://live2.test', $address);
        $this->assertSame('wss://live2.test', $this->pass($class, $student)['server_url']);
        $this->assertSame($two->id, $class->fresh()->media_server_id);
        $this->assertSame(0, $class->fresh()->live_participants_count);
        $this->assertSame(1, LiveAlert::open()->where('type', LiveAlert::SERVER_DOWN)->count());

        // The old server comes back: it no longer speaks for this class, and nobody is moved again.
        $this->stopped = [];
        $this->webhook($class, 2, 'participant_joined', "student_{$student->id}", 'PA_2');
        $this->webhook($class, 1, 'room_finished');
        $this->travel(10)->seconds();
        $this->artisan('pindo:scan-live-alerts')->assertSuccessful();
        $this->assertSame('wss://live2.test', $this->open($class));
        $this->assertSame(1, $class->fresh()->live_participants_count);
        $this->assertSame(20, $class->fresh()->media_seats);
        $this->assertFalse($one->fresh()->isFailing());
        $this->assertSame(0, LiveAlert::open()->where('type', LiveAlert::SERVER_DOWN)->count());

        // The connection cut by the stopped server is closed; the one on the new server is open.
        $this->assertNull(ClassroomAttendance::where('session_id', $class->session_id)->where('user_id', $student->id)->sole()->left_at);
    }

    public function test_one_missed_answer_moves_nobody_but_sends_no_new_class_there(): void
    {
        $this->server(1);
        $this->server(2);
        $running = $this->liveClass(20);
        $this->open($running);

        $this->stopped = ['live1.test'];
        $this->travel(10)->seconds();

        $this->assertSame('wss://live2.test', $this->open($this->liveClass(10)));
        $this->assertSame('wss://live1.test', $this->open($running));
        $this->assertDatabaseMissing('live_alerts', ['type' => LiveAlert::SERVER_DOWN]);
    }

    public function test_the_default_server_is_used_when_ours_are_all_stopped_or_none_exists(): void
    {
        $before = $this->liveClass(10);
        $this->assertSame('wss://default.test', $this->open($before));

        // A class already open there stays there when the first server of ours is added.
        $this->server(1);
        $this->assertSame('wss://default.test', $this->open($before));
        $this->assertSame('wss://live1.test', $this->open($this->liveClass(10)));

        $this->stopped = ['live1.test'];
        $this->travel(10)->seconds();
        $this->assertSame('wss://default.test', $this->open($this->liveClass(10)));
    }

    public function test_a_paused_server_finishes_its_classes_and_takes_no_new_one(): void
    {
        $one = $this->server(1);
        $this->server(2);
        $running = $this->liveClass(20);
        $this->open($running);
        $one->update(['is_enabled' => false]);

        $this->assertSame('wss://live1.test', $this->open($running));
        $this->assertSame('wss://live2.test', $this->open($this->liveClass(10)));
    }

    public function test_an_empty_room_frees_its_places_and_comes_back_to_the_same_server(): void
    {
        $this->server(1);
        $this->server(2);
        $class = $this->liveClass(50);
        $this->open($class);
        $this->webhook($class, 1, 'room_finished');
        $this->assertSame(0, $class->fresh()->media_seats);

        $this->assertSame('wss://live1.test', $this->open($class));
        $this->assertSame(50, $class->fresh()->media_seats);
    }

    public function test_a_webhook_must_be_signed_by_the_server_it_names(): void
    {
        $this->server(1);
        $class = $this->liveClass(5);
        $body = json_encode(['id' => 'EV_X', 'event' => 'room_finished', 'createdAt' => time(), 'room' => ['name' => $class->session_id]]);

        $this->sendWebhook($body, 'APIlive1', $this->secret(2))->assertStatus(401);
        $this->sendWebhook($body, 'APIunknown', $this->secret(1))->assertStatus(401);
        $this->sendWebhook($body, 'APIlive1', $this->secret(1))->assertOk();
    }

    public function test_the_controls_of_a_class_reach_its_own_server(): void
    {
        $this->server(1);
        $class = $this->liveClass(5);
        $student = User::where('role', 'student')->firstOrFail();
        $this->open($class);
        $class->refresh();

        app(SpeakingModeService::class)->grant($class, $student, $class->teacher);
        $admin = User::create(['name' => 'A', 'email' => 'admin@example.com', 'password' => 'Password123!', 'role' => 'admin']);
        $this->assertSame('wss://live1.test', app(LiveOpsService::class)->monitorToken($class, $admin)['server_url']);
        app(LiveOpsService::class)->terminate($class, 'سبب كاف لإنهاء الحصة', $admin);

        foreach (['UpdateParticipant', 'SendData', 'DeleteRoom'] as $method) {
            Http::assertSent(fn (Request $r) => $r->url() === "https://live1.test/twirp/livekit.RoomService/{$method}");
        }
        Http::assertNotSent(fn (Request $r) => str_contains($r->url(), 'default.test'));
    }

    public function test_the_teachers_device_records_on_a_server_without_a_recorder(): void
    {
        config([
            'filesystems.disks.s3.key' => 'k', 'filesystems.disks.s3.secret' => 's', 'filesystems.disks.s3.region' => 'r',
            'filesystems.disks.s3.endpoint' => 'https://storage.test', 'filesystems.disks.s3.bucket' => 'b',
        ]);
        $one = $this->server(1);
        $class = $this->liveClass(5, ['settings' => ['recording_enabled' => true]]);
        $recordings = app(ServerRecordingService::class);
        $this->assertTrue($recordings->recordsOnServer($class));

        $this->assertTrue($this->pass($class, $class->teacher)['session']['recording_enabled']);
        $this->assertFalse($recordings->recordsOnServer($class->fresh()));
        $one->update(['supports_recording' => true]);
        $this->assertTrue($recordings->recordsOnServer($class->fresh()));
    }

    public function test_the_secret_is_encrypted_and_never_serialized(): void
    {
        $server = $this->server(1);

        $this->assertNotSame($this->secret(1), DB::table('media_servers')->value('api_secret'));
        $this->assertSame($this->secret(1), $server->fresh()->api_secret);
        $this->assertArrayNotHasKey('api_secret', $server->fresh()->toArray());
    }

    /* ---------------------------------------------------------------- helpers */

    private function secret(int $n): string
    {
        return str_repeat((string) $n, 40);
    }

    private function server(int $n, int $capacity = 130): MediaServer
    {
        return MediaServer::create([
            'name' => "Server {$n}", 'url' => "wss://live{$n}.test", 'api_key' => "APIlive{$n}",
            'api_secret' => $this->secret($n), 'capacity' => $capacity,
        ])->refresh();
    }

    private function liveClass(int $students, array $extra = []): ClassroomSession
    {
        $n = ++$this->people;
        $teacher = User::create(['name' => 'T', 'email' => "t{$n}@example.com", 'password' => 'x', 'role' => 'teacher']);
        $cohort = StudyCohort::create(['teacher_id' => $teacher->id, 'name' => 'C', 'subject' => 'M', 'academic_level' => '3AS', 'is_active' => true, 'monthly_price' => 2000]);
        DB::table('users')->insert(array_map(fn ($i) => ['name' => 'S', 'email' => "s{$n}@{$i}.example.com", 'password' => 'x', 'role' => 'student'], range(1, $students)));
        $ids = DB::table('users')->where('email', 'like', "s{$n}@%")->pluck('id')->all();
        DB::table('cohort_members')->insert(array_map(fn ($id) => ['cohort_id' => $cohort->id, 'student_id' => $id, 'status' => 'active', 'library_access' => true, 'live_access' => true, 'sessions_quota' => 8, 'sessions_attended' => 0, 'joined_at' => now()->subDay()], $ids));

        return ClassroomSession::create($extra + [
            'user_id' => $teacher->id, 'cohort_id' => $cohort->id, 'title' => "Class {$n}", 'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now()->subMinutes(5), 'started_at' => now()->subMinutes(5),
        ]);
    }

    private function pass(ClassroomSession $class, User $user): array
    {
        return $this->actingAs($user, 'sanctum')
            ->postJson("/api/v1/sessions/{$class->session_id}/token")
            ->assertOk()
            ->json();
    }

    /** The teacher opens (or rejoins) the class; returns the address they are sent to. */
    private function open(ClassroomSession $class): string
    {
        return $this->pass($class, $class->teacher)['server_url'];
    }

    private function webhook(ClassroomSession $class, int $server, string $event, ?string $identity = null, ?string $sid = null): void
    {
        static $id = 0;
        $body = json_encode(array_filter([
            'id' => 'EV_' . (++$id), 'event' => $event, 'createdAt' => now()->timestamp,
            'room' => ['name' => $class->session_id, 'numParticipants' => $event === 'room_finished' ? 0 : 1],
            'participant' => $identity ? ['identity' => $identity, 'sid' => $sid] : null,
        ]));
        $this->sendWebhook($body, "APIlive{$server}", $this->secret($server))->assertOk();
    }

    private function sendWebhook(string $body, string $key, string $secret)
    {
        $b64 = fn ($v) => rtrim(strtr(base64_encode($v), '+/', '-_'), '=');
        $head = $b64(json_encode(['alg' => 'HS256', 'typ' => 'JWT'])) . '.' . $b64(json_encode([
            'iss' => $key, 'nbf' => time() - 10, 'exp' => time() + 300, 'sha256' => base64_encode(hash('sha256', $body, true)),
        ]));
        $jwt = $head . '.' . $b64(hash_hmac('sha256', $head, $secret, true));

        return $this->call('POST', '/api/v1/webhooks/livekit', [], [], [], ['CONTENT_TYPE' => 'application/webhook+json', 'HTTP_AUTHORIZATION' => $jwt], $body);
    }
}
