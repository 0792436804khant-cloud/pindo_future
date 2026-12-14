<?php

namespace Tests\Feature;

use App\Models\ClassroomSession;
use App\Models\LiveQualitySample;
use App\Models\User;
use App\Services\Streaming\LiveQualityReport;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class LiveQualityReportTest extends TestCase
{
    use RefreshDatabase;

    private User $teacher;

    private User $student;

    private ClassroomSession $session;

    protected function setUp(): void
    {
        parent::setUp();
        $this->seed();
        $this->teacher = User::where('email', 'teacher.demo@pindofuture.com')->firstOrFail();
        $this->student = User::where('email', 'student.demo@pindofuture.com')->firstOrFail();
        $this->session = ClassroomSession::create([
            'session_id' => 'SES_REPORT',
            'user_id' => $this->teacher->id,
            'title' => 'Report class',
            'status' => ClassroomSession::STATUS_ENDED,
            'scheduled_at' => now(),
        ]);
    }

    private function add(User $user, string $role, int $second, array $metrics, array $extra = []): void
    {
        LiveQualitySample::create($extra + [
            'classroom_session_id' => $this->session->id,
            'user_id' => $user->id,
            'role' => $role,
            'platform' => 'web',
            'metrics' => $metrics + ['server_host' => 'sfu.example.com'],
            'sampled_at' => now()->startOfDay()->addSeconds($second),
        ]);
    }

    private function teacherSample(int $second, int $height, string $limit, bool $recording, string $path = 'tcp'): void
    {
        $this->add($this->teacher, 'teacher', $second, [
            'recording' => $recording,
            'send' => ['path' => $path, 'rtt_ms' => 100 + $second],
            'out' => [['source' => 'camera', 'codec' => 'H264', 'kbps' => 500 + $second, 'fps' => 20, 'width' => 1280, 'height' => $height, 'limit' => $limit, 'loss_pct' => 2]],
        ]);
    }

    public function test_figures_are_computed_per_direction_track_and_participant(): void
    {
        $this->teacherSample(0, 720, 'bandwidth', false);
        $this->teacherSample(5, 360, 'bandwidth', false);
        $this->teacherSample(10, 720, 'cpu', true);
        $this->teacherSample(15, 720, 'none', true, 'udp');

        foreach (['good', 'poor', 'lost', 'good', 'poor'] as $i => $quality) {
            $this->add($this->student, 'student', $i * 5, [
                'quality' => $quality,
                'recv' => ['path' => 'relay', 'relay_protocol' => 'tls', 'rtt_ms' => 200],
                'in' => [['source' => 'camera', 'freezes' => 1, 'freeze_ms' => 500, 'loss_pct' => $i]],
            ]);
        }

        $report = app(LiveQualityReport::class)->build($this->session);

        $this->assertSame(9, $report['samples']);
        $this->assertSame(['sfu.example.com'], $report['hosts']);
        $this->assertEquals(['tcp' => 75.0, 'udp' => 25.0], $report['paths']['send']);
        $this->assertEquals(['relay/tls' => 100.0], $report['paths']['recv']);
        $this->assertEquals(105.0, $report['network']['teacher']['rtt_ms_median']);
        $this->assertEquals(115.0, $report['network']['teacher']['rtt_ms_p95']);

        $this->assertEquals('camera', $report['teacher_tracks'][0]['source']);
        $this->assertEquals(505.0, $report['teacher_tracks'][0]['kbps_median']);
        $this->assertEquals(['1280x720' => 75.0, '1280x360' => 25.0], $report['teacher_tracks'][0]['sizes']);

        $this->assertSame('bandwidth', array_key_first($report['limits']['camera, all']));
        $this->assertEquals(['bandwidth' => 100.0], $report['limits']['camera, recording off']);
        $this->assertEquals(['cpu' => 50.0, 'none' => 50.0], $report['limits']['camera, recording on']);

        [$teacher, $student] = $report['participants'];
        $this->assertSame(1, $teacher['resolution_drops']);
        $this->assertSame(2, $student['drops']); // good→poor twice; poor→lost is the same drop
        $this->assertSame(5, $student['freezes']);
        $this->assertEquals(2.5, $student['freeze_seconds']);
    }

    public function test_backup_codec_is_a_track_of_its_own(): void
    {
        $this->add($this->teacher, 'teacher', 0, ['out' => [
            ['source' => 'camera', 'kbps' => 900, 'height' => 720],
            ['source' => 'camera', 'backup' => true, 'kbps' => 300, 'height' => 360],
        ]]);

        $report = app(LiveQualityReport::class)->build($this->session);

        $this->assertSame(['camera', 'camera (backup codec)'], array_column($report['teacher_tracks'], 'source'));
        $this->assertSame(0, $report['participants'][0]['resolution_drops']);
    }

    public function test_percentile_uses_the_nearest_rank(): void
    {
        $this->assertNull(LiveQualityReport::percentile([], 50));
        $this->assertSame(7.0, LiveQualityReport::percentile([7], 95));
        $this->assertSame(50.0, LiveQualityReport::percentile(range(1, 100), 50));
        $this->assertSame(95.0, LiveQualityReport::percentile(range(1, 100), 95));
    }

    public function test_command_prints_the_report(): void
    {
        $this->teacherSample(0, 720, 'bandwidth', false);

        $this->artisan('live:quality-report', ['session_id' => 'SES_REPORT'])
            ->expectsOutputToContain('sfu.example.com')
            ->expectsOutputToContain('Sending: tcp 100%')
            ->expectsOutputToContain('camera, all: bandwidth 100%')
            ->assertSuccessful();
    }

    public function test_command_without_a_session_lists_the_measured_classes(): void
    {
        $this->artisan('live:quality-report')->expectsOutputToContain('No class')->assertSuccessful();

        $this->teacherSample(0, 720, 'none', false);
        $this->artisan('live:quality-report')->expectsOutputToContain('SES_REPORT')->assertSuccessful();
    }

    public function test_command_says_when_there_is_nothing_to_report(): void
    {
        $this->artisan('live:quality-report', ['session_id' => 'SES_REPORT'])->assertFailed();
        $this->artisan('live:quality-report', ['session_id' => 'SES_NOPE'])->assertFailed();
    }

    public function test_samples_older_than_thirty_days_are_deleted(): void
    {
        $this->add($this->teacher, 'teacher', 0, [], ['created_at' => now()->subDays(31)]);
        $this->add($this->teacher, 'teacher', 5, [], ['created_at' => now()->subDays(29)]);

        $this->artisan('live:prune-quality-samples')->assertSuccessful();

        $this->assertSame(1, LiveQualitySample::count());
    }
}
