<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Twirp client for the LiveKit Egress API (livekit_egress.proto): records a whole room into one
 * MP4 uploaded straight to S3-compatible storage, through a page of our own (custom template).
 */
class LiveKitEgressService
{
    public function __construct(
        private readonly LiveKitTokenService $tokens,
        private readonly LiveKitRoomService $rooms,
    ) {}

    /** The recorder of the server the class runs on. */
    public function forSession(ClassroomSession $session): self
    {
        return new self($this->tokens->forSession($session), $this->rooms->forSession($session));
    }

    public function isConfigured(): bool
    {
        return $this->tokens->isConfigured();
    }

    /**
     * Starts a RoomComposite egress. `$storage` holds the S3 settings (key, secret, region, endpoint,
     * bucket, path style). Returns the EgressInfo from LiveKit.
     */
    public function startRoomRecording(string $room, string $templateUrl, string $filepath, array $storage): array
    {
        $config = config('streaming.recording');

        return $this->call('StartRoomCompositeEgress', [
            'room_name' => $room,
            'custom_base_url' => $templateUrl,
            'advanced' => [
                'width' => (int) $config['width'],
                'height' => (int) $config['height'],
                'framerate' => (int) $config['framerate'],
                'video_bitrate' => (int) $config['video_kbps'],
                'audio_bitrate' => (int) $config['audio_kbps'],
            ],
            'file_outputs' => [[
                'file_type' => 'MP4',
                'filepath' => $filepath,
                // Otherwise LiveKit leaves a JSON manifest next to every recording in the bucket.
                'disable_manifest' => true,
                's3' => [
                    'access_key' => (string) $storage['key'],
                    'secret' => (string) $storage['secret'],
                    'region' => (string) $storage['region'],
                    'endpoint' => (string) $storage['endpoint'],
                    'bucket' => (string) $storage['bucket'],
                    'force_path_style' => (bool) $storage['path_style'],
                ],
            ]],
        ], $room);
    }

    public function stop(string $egressId): array
    {
        return $this->call('StopEgress', ['egress_id' => $egressId]);
    }

    /** Reads the egress id from an EgressInfo, whichever JSON naming LiveKit used. */
    public static function egressIdOf(array $info): string
    {
        return (string) ($info['egressId'] ?? $info['egress_id'] ?? '');
    }

    private function call(string $method, array $body, ?string $room = null): array
    {
        if (! $this->isConfigured()) {
            throw new StreamingNotConfiguredException('LiveKit is not configured.');
        }
        $grants = ['roomRecord' => true] + ($room !== null ? ['room' => $room] : []);
        $jwt = $this->tokens->generateJwt('pindo-recorder-api', 'Pindo Recorder', $grants);

        $response = Http::withToken($jwt)
            ->acceptJson()
            ->timeout(15)
            ->post($this->rooms->httpBaseUrl() . '/twirp/livekit.Egress/' . $method, (object) $body);

        if ($response->failed()) {
            throw new RuntimeException("LiveKit {$method} failed: HTTP {$response->status()} " . $response->json('msg', ''));
        }

        return $response->json() ?? [];
    }
}
