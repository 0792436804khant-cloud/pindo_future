<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\LiveQualitySample;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\PlatformSettings;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class LiveTelemetryTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    private User $student;

    private User $stranger;

    private ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();

        $this->teacher = User::where('email', 'teacher.demo@pindofuture.com')->firstOrFail();
        $this->student = User::where('email', 'student.demo@pindofuture.com')->firstOrFail();
        $this->stranger = User::create(['name' => 'Stranger', 'email' => 'stranger@example.com', 'password' => 'Password123!', 'role' => 'student']);

        $cohort = StudyCohort::create([
            'teacher_id' => $this->teacher->id,
            'name' => 'فوج القياس',
            'subject' => 'الرياضيات',
            'academic_level' => 'ثالثة ثانوي (BAC)',
            'live_sessions_price' => 2500,
            'library_price' => 1500,
            'bundle_price' => 3500,
            'include_library' => true,
        ]);
        CohortMember::create([
            'cohort_id' => $cohort->id,
            'student_id' => $this->student->id,
            'status' => 'active',
            'joined_at' => now(),
        ]);

        $this->session = ClassroomSession::create([
            'session_id' => 'SES_TELEMETRY',
            'user_id' => $this->teacher->id,
            'cohort_id' => $cohort->id,
            'title' => 'Telemetry class',
            'status' => ClassroomSession::STATUS_ACTIVE,
            'scheduled_at' => now(),
            'started_at' => now(),
        ]);
    }

    private function sample(array $metrics = [], int $ageMs = 0): array
    {
        return [
            'age_ms' => $ageMs,
            'network_type' => 'wifi',
            'metrics' => $metrics + [
                'server_host' => 'sfu.example.com',
                'quality' => 'good',
                'send' => ['path' => 'tcp', 'candidate' => 'host', 'rtt_ms' => 80.5],
                'out' => [['source' => 'camera', 'kbps' => 900, 'fps' => 24, 'width' => 1280, 'height' => 720, 'limit' => 'bandwidth']],
            ],
        ];
    }

    private function send(array $samples, array $overrides = [])
    {
        return $this->postJson('/api/v1/live/telemetry', $overrides + [
            'session_id' => $this->session->session_id,
            'platform' => 'web',
            'samples' => $samples,
        ]);
    }

    public function test_teacher_batch_is_stored_with_measurement_time(): void
    {
        $this->freezeSecond();
        Sanctum::actingAs($this->teacher);

        $this->send([$this->sample([], 10000), $this->sample()])
            ->assertStatus(202)
            ->assertJson(['enabled' => true, 'stored' => 2]);

        $rows = LiveQualitySample::orderBy('id')->get();
        $this->assertSame('teacher', $rows[0]->role);
        $this->assertSame('web', $rows[0]->platform);
        $this->assertSame('wifi', $rows[0]->network_type);
        $this->assertSame('tcp', $rows[0]->metrics['send']['path']);
        $this->assertEquals(now()->subSeconds(10)->timestamp, $rows[0]->sampled_at->timestamp);
        $this->assertCount(2, $this->session->qualitySamples);
    }

    public function test_role_comes_from_the_server_not_the_app(): void
    {
        Sanctum::actingAs($this->student);
        $this->send([$this->sample()], ['role' => 'teacher'])->assertStatus(202);
        $this->assertSame('student', LiveQualitySample::sole()->role);
    }

    public function test_unknown_metrics_are_never_stored(): void
    {
        Sanctum::actingAs($this->student);
        $this->send([$this->sample([
            'ip' => '41.1.2.3',
            'send' => ['path' => 'udp', 'address' => '41.1.2.3'],
            'out' => [['source' => 'camera', 'token' => 'secret']],
        ])])->assertStatus(202);

        $stored = json_encode(LiveQualitySample::sole()->metrics);
        $this->assertStringNotContainsString('41.1.2.3', $stored);
        $this->assertStringNotContainsString('secret', $stored);
        $this->assertStringContainsString('udp', $stored);
    }

    public function test_guests_and_strangers_are_refused(): void
    {
        $this->send([$this->sample()])->assertUnauthorized();

        Sanctum::actingAs($this->stranger);
        $this->send([$this->sample()])->assertForbidden();
        $this->send([$this->sample()], ['session_id' => 'SES_NOPE'])->assertNotFound();
        $this->assertDatabaseCount('live_quality_samples', 0);
    }

    public function test_invalid_batches_are_refused(): void
    {
        Sanctum::actingAs($this->teacher);

        $this->send([])->assertUnprocessable();
        $this->send(array_fill(0, 25, $this->sample()))->assertUnprocessable();
        $this->send([$this->sample()], ['platform' => 'toaster'])->assertUnprocessable();
        $this->send([$this->sample(['send' => ['path' => 'pigeon']])])->assertUnprocessable();
        $this->send([$this->sample(['out' => [['source' => 'camera', 'fps' => -1]]])])->assertUnprocessable();
        $this->assertDatabaseCount('live_quality_samples', 0);
    }

    public function test_endpoint_is_throttled_per_user(): void
    {
        Sanctum::actingAs($this->teacher);
        for ($i = 0; $i < 12; $i++) {
            $this->send([$this->sample()])->assertStatus(202);
        }
        $this->send([$this->sample()])->assertTooManyRequests();

        Sanctum::actingAs($this->student);
        $this->send([$this->sample()])->assertStatus(202);
    }

    public function test_samples_of_a_class_that_ended_long_ago_are_not_stored(): void
    {
        $this->session->update(['status' => ClassroomSession::STATUS_ENDED, 'ended_at' => now()->subHours(2)]);
        Sanctum::actingAs($this->teacher);
        $this->send([$this->sample()])->assertStatus(202)->assertJson(['enabled' => false, 'stored' => 0]);
        $this->assertDatabaseCount('live_quality_samples', 0);
    }

    /** @return bool what the room token tells the app */
    private function tokenSaysEnabled(): bool
    {
        return $this->postJson("/api/v1/sessions/{$this->session->session_id}/token")
            ->assertOk()
            ->assertJsonPath('telemetry.interval_seconds', 5)
            ->json('telemetry.enabled');
    }

    public function test_in_production_only_staff_are_measured_until_the_switch_is_on(): void
    {
        $admin = User::where('role', 'admin')->firstOrFail();
        $this->app['env'] = 'production';

        Sanctum::actingAs($admin);
        $this->assertTrue($this->tokenSaysEnabled());

        Sanctum::actingAs($this->student);
        $this->assertFalse($this->tokenSaysEnabled());
        $this->send([$this->sample()])->assertStatus(202)->assertJson(['enabled' => false, 'stored' => 0]);

        app(PlatformSettings::class)->set('live.quality_telemetry', 1);
        $this->assertTrue($this->tokenSaysEnabled());
        $this->send([$this->sample()])->assertJson(['enabled' => true, 'stored' => 1]);
    }
}
