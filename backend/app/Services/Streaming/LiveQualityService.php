<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\LiveQualitySample;
use App\Models\User;
use App\Services\Admin\PlatformSettings;

/** Stores the quality samples the app measures during live classes and reads them back. */
class LiveQualityService
{
    public const SETTING = 'live.quality_telemetry';

    public const INTERVAL_SECONDS = 5;

    public const FLUSH_SECONDS = 30;

    /** The last batch of a class may arrive a little after it ended. */
    private const LATE_MINUTES = 60;

    public function __construct(private readonly PlatformSettings $settings) {}

    /** Always on for staff and outside production; for everybody else only while the switch is on. */
    public function isEnabledFor(?User $user): bool
    {
        if (! $user) {
            return false; // Guests cannot call the telemetry endpoint.
        }

        return $this->settings->int(self::SETTING) === 1
            || $user->canAccessAdmin()
            || ! app()->environment('production');
    }

    /** @return array{enabled: bool, interval_seconds: int, flush_seconds: int} */
    public function clientConfig(?User $user): array
    {
        return [
            'enabled' => $this->isEnabledFor($user),
            'interval_seconds' => self::INTERVAL_SECONDS,
            'flush_seconds' => self::FLUSH_SECONDS,
        ];
    }

    public function acceptsSamples(ClassroomSession $session): bool
    {
        return ! $session->isEnded()
            || $session->ended_at === null
            || $session->ended_at->gt(now()->subMinutes(self::LATE_MINUTES));
    }

    /**
     * @param  list<array{age_ms: int, network_type?: ?string, metrics: array<string, mixed>}>  $samples  validated
     */
    public function store(ClassroomSession $session, User $user, string $platform, array $samples): int
    {
        $now = now();
        $role = $user->id === $session->user_id ? LiveQualitySample::ROLE_TEACHER : (string) ($user->role ?: 'attendee');

        $rows = array_map(fn (array $sample) => [
            'classroom_session_id' => $session->id,
            'user_id' => $user->id,
            'role' => $role,
            'platform' => $platform,
            'network_type' => $sample['network_type'] ?? null,
            'metrics' => json_encode($sample['metrics'], JSON_THROW_ON_ERROR),
            'sampled_at' => $now->copy()->subMilliseconds((int) $sample['age_ms']),
            'created_at' => $now,
        ], $samples);

        LiveQualitySample::insert($rows);

        return count($rows);
    }
}
