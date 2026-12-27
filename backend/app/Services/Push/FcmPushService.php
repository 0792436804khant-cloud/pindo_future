<?php

namespace App\Services\Push;

use App\Models\AppNotification;
use App\Models\DeviceToken;
use Illuminate\Http\Client\Pool;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Firebase Cloud Messaging sender (HTTP v1 API) without third-party packages:
 * signs a service-account JWT with openssl, exchanges it for an OAuth token and
 * posts one message per device token. Dead tokens are deleted on the fly.
 */
class FcmPushService
{
    /** Phones written to at the same time. */
    private const AT_ONCE = 40;

    private const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';
    private const TOKEN_CACHE_KEY = 'fcm:oauth_access_token';

    private ?array $credentials = null;
    private bool $credentialsLoaded = false;

    public function isConfigured(): bool
    {
        $c = $this->credentials();

        return $c !== null
            && ! empty($c['project_id'])
            && ! empty($c['client_email'])
            && ! empty($c['private_key']);
    }

    /**
     * Push one notification to every registered device of the given users.
     *
     * @param  array<int>  $userIds
     * @return int number of messages accepted by FCM
     */
    public function sendToUsers(array $userIds, string $title, string $body, string $type, array $data = []): int
    {
        if (! $this->isConfigured() || empty($userIds)) {
            return 0;
        }

        $tokens = DeviceToken::whereIn('user_id', array_unique($userIds))->pluck('token')->all();
        if (empty($tokens)) {
            return 0;
        }

        $accessToken = $this->accessToken();
        if ($accessToken === null) {
            return 0;
        }

        // Many phones at a time: one by one, the last student of a big class got "the class started"
        // a minute late, or not at all.
        $url = "https://fcm.googleapis.com/v1/projects/{$this->credentials()['project_id']}/messages:send";
        $sent = 0;
        foreach (array_chunk($tokens, self::AT_ONCE) as $batch) {
            $answers = Http::pool(fn (Pool $pool) => array_map(
                fn (string $token) => $pool->withToken($accessToken)
                    ->timeout((int) config('notifications.fcm.timeout', 10))
                    ->acceptJson()
                    ->post($url, $this->buildMessage($token, $title, $body, $type, $data)),
                $batch,
            ));
            foreach ($batch as $i => $token) {
                $sent += (int) $this->accepted($answers[$i] ?? null, $token);
            }
        }

        return $sent;
    }

    /**
     * FCM v1 message: a visible notification (shown by Android even when the app is killed)
     * plus string data the app uses for routing (session id, action...).
     */
    public function buildMessage(string $token, string $title, string $body, string $type, array $data = []): array
    {
        $channelKey = AppNotification::channelFor($type, $data);
        $channel = config("notifications.channels.{$channelKey}");
        $isLive = $channelKey === 'live';

        $payload = ['type' => $type, 'channel' => $channel['id']];
        foreach ($data as $key => $value) {
            if ($value === null || is_array($value) || is_object($value)) {
                continue;
            }
            $payload[(string) $key] = is_bool($value) ? ($value ? '1' : '0') : (string) $value;
        }

        $androidNotification = [
            'channel_id' => $channel['id'],
            'sound' => $channel['sound'],
            'notification_priority' => $isLive ? 'PRIORITY_MAX' : 'PRIORITY_HIGH',
            'visibility' => 'PUBLIC',
            'default_vibrate_timings' => true,
        ];
        if (! empty($data['session_id'])) {
            // Same tag = a newer alert about the same session replaces the old one in the tray.
            $androidNotification['tag'] = 'session_'.$data['session_id'];
        }

        return [
            'message' => [
                'token' => $token,
                'notification' => ['title' => $title, 'body' => $body],
                'data' => $payload,
                'android' => [
                    'priority' => 'HIGH',
                    'ttl' => $isLive ? '900s' : '86400s',
                    'notification' => $androidNotification,
                ],
                'webpush' => [
                    'headers' => ['Urgency' => $isLive ? 'high' : 'normal'],
                ],
            ],
        ];
    }

    private function accepted(mixed $response, string $token): bool
    {
        if (! $response instanceof Response) {
            Log::warning('FCM send failed: ' . ($response instanceof \Throwable ? $response->getMessage() : 'no answer'));

            return false;
        }

        if ($response->successful()) {
            return true;
        }

        $status = $response->json('error.status');
        $errorCode = collect($response->json('error.details', []))->pluck('errorCode')->filter()->first();

        // Token uninstalled / rotated / malformed: never retry it.
        if ($response->status() === 404 || $status === 'NOT_FOUND' || $errorCode === 'UNREGISTERED'
            || ($status === 'INVALID_ARGUMENT' && $errorCode === 'INVALID_ARGUMENT')) {
            DeviceToken::where('token', $token)->delete();

            return false;
        }

        if ($response->status() === 401) {
            Cache::forget(self::TOKEN_CACHE_KEY);
        }

        Log::warning('FCM send rejected', ['status' => $response->status(), 'error' => $status, 'code' => $errorCode]);

        return false;
    }

    private function accessToken(): ?string
    {
        $cached = Cache::get(self::TOKEN_CACHE_KEY);
        if (is_string($cached) && $cached !== '') {
            return $cached;
        }

        $c = $this->credentials();
        $now = time();
        $tokenUri = $c['token_uri'] ?? 'https://oauth2.googleapis.com/token';

        $jwt = $this->signJwt([
            'iss' => $c['client_email'],
            'scope' => self::SCOPE,
            'aud' => $tokenUri,
            'iat' => $now,
            'exp' => $now + 3600,
        ], $c['private_key']);

        if ($jwt === null) {
            Log::error('FCM: could not sign the service-account JWT (invalid private_key).');

            return null;
        }

        try {
            $response = Http::asForm()->timeout((int) config('notifications.fcm.timeout', 10))->post($tokenUri, [
                'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
                'assertion' => $jwt,
            ]);
        } catch (\Throwable $e) {
            Log::warning('FCM OAuth request failed: '.$e->getMessage());

            return null;
        }

        $token = $response->json('access_token');
        if (! $response->successful() || ! is_string($token)) {
            Log::error('FCM OAuth token rejected', ['status' => $response->status(), 'error' => $response->json('error')]);

            return null;
        }

        $ttl = max(60, ((int) $response->json('expires_in', 3600)) - 300);
        Cache::put(self::TOKEN_CACHE_KEY, $token, $ttl);

        return $token;
    }

    private function signJwt(array $claims, string $privateKey): ?string
    {
        $segments = [
            $this->base64Url(json_encode(['alg' => 'RS256', 'typ' => 'JWT'])),
            $this->base64Url(json_encode($claims)),
        ];
        $input = implode('.', $segments);

        $key = openssl_pkey_get_private($privateKey);
        if ($key === false || ! openssl_sign($input, $signature, $key, OPENSSL_ALGO_SHA256)) {
            return null;
        }

        return $input.'.'.$this->base64Url($signature);
    }

    private function base64Url(string $value): string
    {
        return rtrim(strtr(base64_encode($value), '+/', '-_'), '=');
    }

    private function credentials(): ?array
    {
        if ($this->credentialsLoaded) {
            return $this->credentials;
        }
        $this->credentialsLoaded = true;

        $raw = trim((string) config('notifications.fcm.credentials', ''));
        if ($raw === '') {
            return $this->credentials = null;
        }

        if (! str_starts_with($raw, '{')) {
            $decoded = base64_decode($raw, true);
            $raw = $decoded !== false ? $decoded : $raw;
        }

        $json = json_decode($raw, true);

        return $this->credentials = is_array($json) ? $json : null;
    }
}
