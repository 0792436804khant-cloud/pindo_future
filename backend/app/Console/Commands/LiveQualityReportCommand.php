<?php

namespace App\Console\Commands;

use App\Models\ClassroomSession;
use App\Services\Streaming\LiveQualityReport;
use Illuminate\Console\Command;

class LiveQualityReportCommand extends Command
{
    protected $signature = 'live:quality-report {session_id? : Public session id, e.g. SES_AB12CD34; leave out to list the measured classes}';

    protected $description = 'Connection path (UDP/TCP/relay), delay, loss and what limited the teacher video in one class';

    public function handle(LiveQualityReport $reports): int
    {
        if (! $this->argument('session_id')) {
            return $this->listMeasuredClasses();
        }

        $session = ClassroomSession::bySessionId((string) $this->argument('session_id'))->first();
        if (! $session) {
            $this->error('Session not found.');

            return self::FAILURE;
        }

        $report = $reports->build($session);
        if ($report['samples'] === 0) {
            $this->warn('No quality samples for this session. Was live quality measurement switched on?');

            return self::FAILURE;
        }

        $this->info("Live quality: {$session->session_id}");
        $this->line("Samples: {$report['samples']} over {$report['minutes']} min");
        $this->line('Media server: ' . ($report['hosts'] ? implode(', ', $report['hosts']) : 'unknown'));

        $this->newLine();
        $this->info('Connection path (% of samples)');
        foreach (['send' => 'Sending', 'recv' => 'Receiving'] as $direction => $label) {
            $this->line("  {$label}: " . $this->sharesText($report['paths'][$direction]));
        }

        $this->newLine();
        $this->info('Network (median / p95)');
        $this->table(['', 'RTT ms', 'Jitter ms', 'Loss out %', 'Loss in %'], array_map(fn ($group, $n) => [
            $group,
            $this->pair($n, 'rtt_ms'),
            $this->pair($n, 'jitter_ms'),
            $this->pair($n, 'loss_out_pct'),
            $this->pair($n, 'loss_in_pct'),
        ], array_keys($report['network']), $report['network']));

        $this->info('Teacher outgoing tracks');
        $this->table(['Track', 'kbps median / p95', 'FPS median / worst 5%', 'Resolution', 'Codec'], array_map(fn ($t) => [
            $t['source'],
            $this->value($t['kbps_median']) . ' / ' . $this->value($t['kbps_p95']),
            $this->value($t['fps_median']) . ' / ' . $this->value($t['fps_p5']),
            $this->sharesText($t['sizes']),
            implode(', ', $t['codecs']) ?: '-',
        ], $report['teacher_tracks']));

        $this->info('What limited the teacher video (% of samples, top reason first)');
        foreach ($report['limits'] as $bucket => $shares) {
            $this->line("  {$bucket}: " . $this->sharesText($shares));
        }

        $this->newLine();
        $this->info('Participants');
        $this->table(
            ['User', 'Role', 'Platform', 'Network', 'Path', 'RTT', 'Loss p95', 'Quality drops', 'Resolution drops', 'Freezes'],
            array_map(fn ($p) => [
                "#{$p['id']}",
                $p['role'],
                $p['platform'],
                implode(', ', $p['networks']) ?: '-',
                $this->sharesText($p['paths']),
                $this->value($p['rtt_median']) . ' / ' . $this->value($p['rtt_p95']),
                $this->value($p['loss_p95']),
                $p['drops'],
                $p['resolution_drops'],
                "{$p['freezes']} ({$p['freeze_seconds']} s)",
            ], $report['participants']),
        );

        return self::SUCCESS;
    }

    private function listMeasuredClasses(): int
    {
        $sessions = ClassroomSession::query()
            ->whereHas('qualitySamples')
            ->withCount('qualitySamples')
            ->latest('started_at')
            ->limit(10)
            ->get();

        if ($sessions->isEmpty()) {
            $this->warn('No class has been measured yet.');

            return self::SUCCESS;
        }

        $this->table(['Session', 'Started (UTC)', 'Samples'], $sessions->map(fn (ClassroomSession $s) => [
            $s->session_id, $s->started_at?->format('Y-m-d H:i') ?? '-', $s->quality_samples_count,
        ])->all());

        return self::SUCCESS;
    }

    /** @param array<string, float> $shares */
    private function sharesText(array $shares): string
    {
        return $shares === []
            ? 'not measured'
            : implode(', ', array_map(fn ($name, $percent) => "{$name} {$percent}%", array_keys($shares), $shares));
    }

    private function pair(array $network, string $metric): string
    {
        return $this->value($network["{$metric}_median"] ?? null) . ' / ' . $this->value($network["{$metric}_p95"] ?? null);
    }

    private function value(?float $number): string
    {
        return $number === null ? '-' : (string) $number;
    }
}
