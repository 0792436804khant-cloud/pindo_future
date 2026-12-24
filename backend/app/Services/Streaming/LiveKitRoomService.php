<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\MediaServer;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Http;
use RuntimeException;

/**
 * Server-side control of LiveKit rooms (Twirp RoomService API): list rooms and participants,
 * remove or mute a participant, send a data message, close a room. Used by Live Ops.
 */
class LiveKitRoomService
{
    public function __construct(
        private readonly LiveKitTokenService $tokens,
        private readonly int $timeout = 8,
    ) {}

    /** The rooms of one of our own servers; null is the default server. */
    public function forServer(?MediaServer $server): self
    {
        return new self($this->tokens->forServer($server), $this->timeout);
    }

    /** The rooms of the server the class runs on. */
    public function forSession(ClassroomSession $session): self
    {
        return $this->forServer($session->mediaServer);
    }

    public function withTimeout(int $seconds): self
    {
        return new self($this->tokens, $seconds);
    }

    public function isConfigured(): bool
    {
        return $this->tokens->isConfigured();
    }

    /** @return list<array<string, mixed>> */
    public function listRooms(): array
    {
        return $this->call('ListRooms', [], ['roomList' => true])['rooms'] ?? [];
    }

    /** @return list<array<string, mixed>> */
    public function listParticipants(string $room): array
    {
        return $this->call('ListParticipants', ['room' => $room], ['room' => $room, 'roomAdmin' => true])['participants'] ?? [];
    }

    public function removeParticipant(string $room, string $identity): void
    {
        $this->call('RemoveParticipant', ['room' => $room, 'identity' => $identity], ['room' => $room, 'roomAdmin' => true]);
    }

    /** Mutes every published audio track of a participant. Returns how many were muted. */
    public function muteParticipantAudio(string $room, string $identity): int
    {
        $participant = $this->call('GetParticipant', ['room' => $room, 'identity' => $identity], ['room' => $room, 'roomAdmin' => true]);
        $muted = 0;
        foreach ($participant['tracks'] ?? [] as $track) {
            $type = $track['type'] ?? null;
            if ($type === 'AUDIO' || $type === 0 || ($track['source'] ?? null) === 'MICROPHONE') {
                $this->call('MutePublishedTrack', [
                    'room' => $room,
                    'identity' => $identity,
                    'track_sid' => $track['sid'],
                    'muted' => true,
                ], ['room' => $room, 'roomAdmin' => true]);
                $muted++;
            }
        }

        return $muted;
    }

    /**
     * Replace a participant's permissions (RoomService UpdateParticipant). LiveKit replaces the
     * whole ParticipantPermission, so every field is sent: a missing one would become false.
     * Revoking can_publish makes LiveKit unpublish the participant's tracks.
     *
     * @param  list<string>  $publishSources  TrackSource names, e.g. ['MICROPHONE'].
     */
    public function updateParticipantPermission(
        string $room,
        string $identity,
        bool $canPublish,
        array $publishSources,
        bool $canPublishData,
    ): void {
        $this->call('UpdateParticipant', [
            'room' => $room,
            'identity' => $identity,
            'permission' => [
                'can_subscribe' => true,
                'can_publish' => $canPublish,
                'can_publish_data' => $canPublishData,
                'can_publish_sources' => $canPublish ? array_values($publishSources) : [],
            ],
        ], ['room' => $room, 'roomAdmin' => true]);
    }

    /** Broadcast a JSON message to everyone in the room on a topic (the apps show `admin_message`). */
    public function sendData(string $room, string $topic, array $message): void
    {
        $this->call('SendData', [
            'room' => $room,
            'data' => base64_encode(json_encode($message, JSON_UNESCAPED_UNICODE)),
            'kind' => 'RELIABLE',
            'topic' => $topic,
        ], ['room' => $room, 'roomAdmin' => true]);
    }

    public function deleteRoom(string $room): void
    {
        $this->call('DeleteRoom', ['room' => $room], ['roomCreate' => true]);
    }

    /** HTTP(S) base of the LiveKit server, from its ws(s) URL. */
    public function httpBaseUrl(): string
    {
        $url = rtrim($this->tokens->getServerUrl(), '/');

        return preg_replace(['#^wss://#', '#^ws://#'], ['https://', 'http://'], $url);
    }

    private function call(string $method, array $body, array $grants): array
    {
        if (! $this->isConfigured()) {
            throw new StreamingNotConfiguredException('LiveKit is not configured.');
        }
        $jwt = $this->tokens->generateJwt('pindo-admin-api', 'Pindo Admin', $grants);

        /** @var Response $response */
        $response = Http::withToken($jwt)
            ->acceptJson()
            ->timeout($this->timeout)
            ->post($this->httpBaseUrl() . '/twirp/livekit.RoomService/' . $method, (object) $body);

        if ($response->failed()) {
            // Twirp "not_found": the room or participant is already gone, which is what we wanted.
            if ($response->json('code') === 'not_found') {
                return [];
            }
            throw new RuntimeException("LiveKit {$method} failed: HTTP {$response->status()} " . $response->json('msg', ''));
        }

        return $response->json() ?? [];
    }
}
