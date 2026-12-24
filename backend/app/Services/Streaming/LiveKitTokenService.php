<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\MediaServer;
use App\Models\User;
use InvalidArgumentException;

class LiveKitTokenService
{
    protected string $apiKey;
    protected string $apiSecret;
    protected string $serverUrl;
    protected int $tokenTtl;

    public function __construct(
        ?string $apiKey = null,
        ?string $apiSecret = null,
        ?string $serverUrl = null,
        ?int $tokenTtl = null
    ) {
        $this->apiKey = (string) ($apiKey ?? config('streaming.livekit.api_key') ?? '');
        $this->apiSecret = (string) ($apiSecret ?? config('streaming.livekit.api_secret') ?? '');
        $this->serverUrl = (string) ($serverUrl ?? config('streaming.livekit.url') ?? '');
        $this->tokenTtl = $tokenTtl ?? config('streaming.livekit.token_ttl', 21600);
    }

    public function getServerUrl(): string
    {
        return $this->serverUrl;
    }

    public function getApiKey(): string
    {
        return $this->apiKey;
    }

    /** The same service signing for one of our own servers; null is the default server. */
    public function forServer(?MediaServer $server): self
    {
        return $server
            ? new self($server->api_key, $server->api_secret, $server->url, $this->tokenTtl)
            : $this;
    }

    /** Signs for the server the class runs on. */
    public function forSession(ClassroomSession $session): self
    {
        return $this->forServer($session->mediaServer);
    }

    /** Signs for the server a webhook says it comes from. Its signature must still be checked. */
    public function forWebhook(string $token): self
    {
        $claims = json_decode($this->base64UrlDecode(explode('.', $token)[1] ?? ''), true);
        $apiKey = is_array($claims) ? (string) ($claims['iss'] ?? '') : '';

        return $this->forServer($apiKey !== '' && $apiKey !== $this->apiKey
            ? MediaServer::where('api_key', $apiKey)->first()
            : null);
    }

    /**
     * Create token for a Teacher / Host (Publisher + Room Admin grants).
     */
    public function createTeacherToken(ClassroomSession $session, User $teacher): array
    {
        $grants = [
            'room' => $session->session_id,
            'roomJoin' => true,
            'canPublish' => true,
            'canSubscribe' => true,
            'canPublishData' => true,
            'roomAdmin' => true,
            'roomRecord' => (bool) ($session->settings['recording_enabled'] ?? false),
        ];

        $metadata = [
            'user_id' => $teacher->id,
            'role' => 'teacher',
            'teacher_id' => $teacher->teacher_id,
            'session_id' => $session->session_id,
        ];

        $server = $this->forSession($session);
        $token = $server->generateJwt(
            identity: "teacher_{$teacher->id}",
            name: $teacher->name,
            grants: $grants,
            metadata: $metadata
        );

        return [
            'token' => $token,
            'server_url' => $server->serverUrl,
            'room' => $session->session_id,
            'identity' => "teacher_{$teacher->id}",
            'role' => 'teacher',
            'can_publish' => true,
            'can_subscribe' => true,
            'expires_in' => $this->tokenTtl,
        ];
    }

    /**
     * Create token for an enrolled Student (Subscriber + Chat Data grant).
     */
    public function createStudentToken(ClassroomSession $session, User $student): array
    {
        $canChat = (bool) ($session->settings['allow_chat'] ?? true);

        $grants = [
            'room' => $session->session_id,
            'roomJoin' => true,
            'canPublish' => false, // Listen-only subscriber
            'canSubscribe' => true,
            'canPublishData' => $canChat,
            'roomAdmin' => false,
            'roomRecord' => false,
        ];

        $watermark = $student->guardian_link_code
            ? "{$student->name} • {$student->guardian_link_code}"
            : "{$student->name} • {$student->email}";

        $metadata = [
            'user_id' => $student->id,
            'role' => 'student',
            'session_id' => $session->session_id,
            'watermark' => $watermark,
        ];

        $server = $this->forSession($session);
        $token = $server->generateJwt(
            identity: "student_{$student->id}",
            name: $student->name,
            grants: $grants,
            metadata: $metadata
        );

        return [
            'token' => $token,
            'server_url' => $server->serverUrl,
            'room' => $session->session_id,
            'identity' => "student_{$student->id}",
            'role' => 'student',
            'watermark_text' => $watermark,
            'can_publish' => false,
            'can_subscribe' => true,
            'expires_in' => $this->tokenTtl,
        ];
    }

    /**
     * Create token for a Parent or Guest attendee.
     */
    public function createAttendeeToken(
        ClassroomSession $session,
        string $identity,
        string $name,
        string $role = 'attendee'
    ): array {
        $canChat = (bool) ($session->settings['allow_chat'] ?? true);

        $grants = [
            'room' => $session->session_id,
            'roomJoin' => true,
            'canPublish' => false,
            'canSubscribe' => true,
            'canPublishData' => $canChat,
            'roomAdmin' => false,
            'roomRecord' => false,
        ];

        $metadata = [
            'role' => $role,
            'session_id' => $session->session_id,
        ];

        $server = $this->forSession($session);
        $token = $server->generateJwt(
            identity: $identity,
            name: $name,
            grants: $grants,
            metadata: $metadata
        );

        return [
            'token' => $token,
            'server_url' => $server->serverUrl,
            'room' => $session->session_id,
            'identity' => $identity,
            'role' => $role,
            'can_publish' => false,
            'can_subscribe' => true,
            'expires_in' => $this->tokenTtl,
        ];
    }

    /**
     * Token for LiveKit's recorder page: hidden from the class, watches everything, publishes no
     * media, and may only ask the teacher's app for the state of the class (stage, board).
     */
    public function createRecorderToken(ClassroomSession $session, string $identity): string
    {
        return $this->forSession($session)->generateJwt(
            identity: $identity,
            name: 'تسجيل الحصة',
            grants: [
                'room' => $session->session_id,
                'roomJoin' => true,
                'canPublish' => false,
                'canSubscribe' => true,
                'canPublishData' => true,
                'hidden' => true,
                'recorder' => true,
            ],
            metadata: ['role' => 'recorder', 'session_id' => $session->session_id],
        );
    }

    /**
     * Generate an RFC 7519 compliant HMAC-SHA256 JWT specifically formatted for LiveKit SFU.
     */
    public function generateJwt(
        string $identity,
        string $name,
        array $grants,
        array $metadata = []
    ): string {
        $this->assertConfigured();

        $issuedAt = time();
        $notBefore = $issuedAt - 10; // 10s clock drift allowance
        $expiresAt = $issuedAt + $this->tokenTtl;

        $header = [
            'alg' => 'HS256',
            'typ' => 'JWT',
        ];

        $payload = [
            'iss' => $this->apiKey,
            'sub' => $identity,
            'iat' => $issuedAt,
            'nbf' => $notBefore,
            'exp' => $expiresAt,
            'name' => $name,
            'metadata' => json_encode($metadata),
            'video' => $grants,
        ];

        $encodedHeader = $this->base64UrlEncode(json_encode($header));
        $encodedPayload = $this->base64UrlEncode(json_encode($payload));

        $signature = hash_hmac(
            'sha256',
            "{$encodedHeader}.{$encodedPayload}",
            $this->apiSecret,
            true
        );

        $encodedSignature = $this->base64UrlEncode($signature);

        return "{$encodedHeader}.{$encodedPayload}.{$encodedSignature}";
    }

    /**
     * Validate and decode a LiveKit JWT token.
     */
    public function validateToken(string $token): array
    {
        $this->assertConfigured();

        $parts = explode('.', $token);
        if (count($parts) !== 3) {
            throw new InvalidArgumentException('Malformed JWT token structure.');
        }

        [$encodedHeader, $encodedPayload, $encodedSignature] = $parts;

        // Verify Signature
        $expectedSignature = hash_hmac(
            'sha256',
            "{$encodedHeader}.{$encodedPayload}",
            $this->apiSecret,
            true
        );

        if (! hash_equals($this->base64UrlDecode($encodedSignature), $expectedSignature)) {
            throw new InvalidArgumentException('Invalid JWT signature.');
        }

        $payload = json_decode($this->base64UrlDecode($encodedPayload), true);
        if (! is_array($payload)) {
            throw new InvalidArgumentException('Invalid JWT payload.');
        }

        // Verify Expiration
        if (isset($payload['exp']) && time() >= $payload['exp']) {
            throw new InvalidArgumentException('JWT token has expired.');
        }

        // Verify Not Before
        if (isset($payload['nbf']) && time() < $payload['nbf']) {
            throw new InvalidArgumentException('JWT token is not valid yet.');
        }

        return $payload;
    }

    protected function base64UrlEncode(string $data): string
    {
        return rtrim(strtr(base64_encode($data), '+/', '-_'), '=');
    }

    protected function base64UrlDecode(string $data): string
    {
        $remainder = strlen($data) % 4;
        if ($remainder) {
            $data .= str_repeat('=', 4 - $remainder);
        }

        return base64_decode(strtr($data, '-_', '+/'));
    }

    public function isConfigured(): bool
    {
        return $this->apiKey !== '' && strlen($this->apiSecret) >= 32 && $this->serverUrl !== '';
    }

    /**
     * Never sign tokens with a missing or weak secret.
     *
     * @throws StreamingNotConfiguredException
     */
    protected function assertConfigured(): void
    {
        if (! $this->isConfigured()) {
            throw new StreamingNotConfiguredException(
                'LiveKit is not configured: set LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET (32+ chars).'
            );
        }
    }
}
