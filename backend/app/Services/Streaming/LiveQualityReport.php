<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\LiveQualitySample;

/** Turns the raw samples of one class into the figures printed by `live:quality-report`. */
class LiveQualityReport
{
    private const QUALITY_RANK = ['lost' => 0, 'poor' => 1, 'good' => 2, 'excellent' => 3];

    private const UNKNOWN = 'unknown';

    /**
     * @return array{
     *     samples: int, hosts: list<string>, minutes: float,
     *     paths: array<string, array<string, float>>,
     *     network: array<string, array<string, ?float>>,
     *     teacher_tracks: list<array<string, mixed>>,
     *     limits: array<string, array<string, float>>,
     *     participants: list<array<string, mixed>>
     * }
     */
    public function build(ClassroomSession $session): array
    {
        $hosts = [];
        $paths = ['send' => [], 'recv' => []];
        $network = [];
        $tracks = [];
        $limits = [];
        $people = [];
        $count = 0;
        $first = null;
        $last = null;

        $samples = LiveQualitySample::query()
            ->where('classroom_session_id', $session->id)
            ->orderBy('sampled_at')->orderBy('id')
            ->lazy(1000);

        foreach ($samples as $sample) {
            $count++;
            $first ??= $sample->sampled_at;
            $last = $sample->sampled_at;
            $m = $sample->metrics ?? [];
            $isTeacher = $sample->role === LiveQualitySample::ROLE_TEACHER;
            $group = $isTeacher ? 'teacher' : 'students';

            if (! empty($m['server_host'])) {
                $hosts[$m['server_host']] = true;
            }

            $key = "{$sample->user_id}:{$sample->platform}";
            $person = $people[$key] ?? [
                'id' => $sample->user_id, 'role' => $sample->role, 'platform' => $sample->platform,
                'networks' => [], 'paths' => [], 'samples' => 0, 'rtt' => [], 'loss' => [],
                'drops' => 0, 'freezes' => 0, 'freeze_ms' => 0.0, 'rank' => null, 'heights' => [], 'resolution_drops' => 0,
            ];
            $person['samples']++;
            if ($sample->network_type) {
                $person['networks'][$sample->network_type] = true;
            }

            foreach (['send', 'recv'] as $direction) {
                if (empty($m[$direction])) {
                    continue;
                }
                $path = $this->pathLabel($m[$direction]);
                $paths[$direction][$path] = ($paths[$direction][$path] ?? 0) + 1;
                $person['paths'][$path] = ($person['paths'][$path] ?? 0) + 1;
                if (isset($m[$direction]['rtt_ms'])) {
                    $network[$group]['rtt_ms'][] = $person['rtt'][] = (float) $m[$direction]['rtt_ms'];
                }
            }

            foreach (['out', 'in'] as $direction) {
                foreach ($m[$direction] ?? [] as $track) {
                    if (isset($track['loss_pct'])) {
                        $network[$group]["loss_{$direction}_pct"][] = $person['loss'][] = (float) $track['loss_pct'];
                    }
                    if (isset($track['jitter_ms'])) {
                        $network[$group]['jitter_ms'][] = (float) $track['jitter_ms'];
                    }
                    $person['freezes'] += (int) ($track['freezes'] ?? 0);
                    $person['freeze_ms'] += (float) ($track['freeze_ms'] ?? 0);
                }
            }

            // A drop = the connection went from good/excellent to poor/lost.
            $rank = self::QUALITY_RANK[$m['quality'] ?? ''] ?? null;
            if ($rank !== null) {
                if ($person['rank'] !== null && $person['rank'] >= 2 && $rank <= 1) {
                    $person['drops']++;
                }
                $person['rank'] = $rank;
            }

            if ($isTeacher) {
                foreach ($m['out'] ?? [] as $track) {
                    $this->addTeacherTrack($tracks, $limits, $person, $track, ! empty($m['recording']));
                }
            }

            $people[$key] = $person;
        }

        return [
            'samples' => $count,
            'hosts' => array_keys($hosts),
            'minutes' => $first && $last ? round($first->diffInSeconds($last) / 60, 1) : 0.0,
            'paths' => array_map(fn ($counts) => $this->shares($counts), $paths),
            'network' => array_map(fn ($group) => $this->spread($group), $network),
            'teacher_tracks' => array_map(fn ($source, $t) => [
                'source' => $source,
                'kbps_median' => self::percentile($t['kbps'] ?? [], 50),
                'kbps_p95' => self::percentile($t['kbps'] ?? [], 95),
                'fps_median' => self::percentile($t['fps'] ?? [], 50),
                'fps_p5' => self::percentile($t['fps'] ?? [], 5),
                'sizes' => $this->shares($t['sizes'] ?? []),
                'codecs' => array_keys($t['codecs'] ?? []),
            ], array_keys($tracks), $tracks),
            'limits' => array_map(fn ($counts) => $this->shares($counts), $limits),
            'participants' => array_values(array_map(fn ($p) => [
                'id' => $p['id'],
                'role' => $p['role'],
                'platform' => $p['platform'],
                'networks' => array_keys($p['networks']),
                'paths' => $this->shares($p['paths']),
                'samples' => $p['samples'],
                'rtt_median' => self::percentile($p['rtt'], 50),
                'rtt_p95' => self::percentile($p['rtt'], 95),
                'loss_p95' => self::percentile($p['loss'], 95),
                'drops' => $p['drops'],
                'resolution_drops' => $p['resolution_drops'],
                'freezes' => $p['freezes'],
                'freeze_seconds' => round($p['freeze_ms'] / 1000, 1),
            ], $people)),
        ];
    }

    private function addTeacherTrack(array &$tracks, array &$limits, array &$person, array $track, bool $recording): void
    {
        // The backup codec is a second encoding of the same picture: counted apart.
        $source = $track['source'] . (empty($track['backup']) ? '' : ' (backup codec)');
        foreach (['kbps', 'fps'] as $metric) {
            if (isset($track[$metric])) {
                $tracks[$source][$metric][] = (float) $track[$metric];
            }
        }
        if (! empty($track['codec'])) {
            $tracks[$source]['codecs'][$track['codec']] = true;
        }
        $tracks[$source] ??= [];

        if (! empty($track['height'])) {
            $size = ($track['width'] ?? '?') . 'x' . $track['height'];
            $tracks[$source]['sizes'][$size] = ($tracks[$source]['sizes'][$size] ?? 0) + 1;
            $previous = $person['heights'][$source] ?? null;
            if ($previous !== null && $track['height'] < $previous) {
                $person['resolution_drops']++;
            }
            $person['heights'][$source] = $track['height'];
        }

        if (! empty($track['limit'])) {
            foreach (['all', $recording ? 'recording on' : 'recording off'] as $bucket) {
                $limits["{$source}, {$bucket}"][$track['limit']] = ($limits["{$source}, {$bucket}"][$track['limit']] ?? 0) + 1;
            }
        }
    }

    /** udp | tcp | relay/udp | relay/tcp | relay/tls | relay | unknown */
    private function pathLabel(array $direction): string
    {
        $path = $direction['path'] ?? null;
        if ($path === null) {
            return self::UNKNOWN;
        }

        return $path === 'relay' && ! empty($direction['relay_protocol'])
            ? "relay/{$direction['relay_protocol']}"
            : $path;
    }

    /** @return array<string, float> percentages, largest first */
    private function shares(array $counts): array
    {
        $total = array_sum($counts);
        arsort($counts);

        return $total === 0 ? [] : array_map(fn ($n) => round($n * 100 / $total, 1), $counts);
    }

    /** @return array<string, ?float> */
    private function spread(array $group): array
    {
        $out = [];
        foreach ($group as $metric => $values) {
            $out["{$metric}_median"] = self::percentile($values, 50);
            $out["{$metric}_p95"] = self::percentile($values, 95);
        }

        return $out;
    }

    /** Nearest-rank percentile; null when there is nothing to measure. */
    public static function percentile(array $values, float $percent): ?float
    {
        if ($values === []) {
            return null;
        }
        sort($values);
        $rank = max(1, (int) ceil($percent / 100 * count($values)));

        return round($values[$rank - 1], 1);
    }
}
