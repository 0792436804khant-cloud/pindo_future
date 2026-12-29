<?php

namespace App\Services\Push;

use App\Models\AppNotification;
use App\Models\PlatformSetting;
use App\Models\User;
use App\Models\WebPushSubscription;
use Illuminate\Contracts\Encryption\DecryptException;
use Illuminate\Database\UniqueConstraintViolationException;
use Illuminate\Http\Client\Pool;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Crypt;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;

/**
 * Notifications on iPhone (home-screen app, iOS 16.4+) and in browsers while the app is closed.
 * Standard web push: free, no account anywhere, and Apple/Google/Mozilla only carry a message
 * they cannot read.
 */
class WebPushService
{
    private const AT_ONCE = 40;

    private const KEY_SETTING = 'push.web_private_key';

    /**
     * The push services of the browsers. The address comes from the browser, so anything else is
     * refused: the server must never be made to call an arbitrary address.
     */
    private const SERVICES = ['fcm.googleapis.com', 'push.apple.com', 'push.services.mozilla.com', 'notify.windows.com'];

    private ?string $privateKey = null;

    public static function isPushService(string $endpoint): bool
    {
        $parts = parse_url($endpoint);
        if (! is_array($parts) || ($parts['scheme'] ?? '') !== 'https' || isset($parts['user']) || isset($parts['pass'])
            || ! in_array($parts['port'] ?? 443, [443], true)) {
            return false;
        }
        $host = strtolower($parts['host'] ?? '');
        foreach (self::SERVICES as $service) {
            if ($host === $service || str_ends_with($host, '.'.$service)) {
                return true;
            }
        }

        return false;
    }

    public function publicKey(): string
    {
        return WebPushCrypto::publicKeyOf($this->privateKey());
    }

    /** Remembers this browser for the person now signed in on it (whoever used it before stops receiving there). */
    public function subscribe(User $user, string $endpoint, string $p256dh, string $auth): WebPushSubscription
    {
        $subscription = WebPushSubscription::updateOrCreate(
            ['endpoint_hash' => WebPushSubscription::hashOf($endpoint)],
            ['user_id' => $user->id, 'endpoint' => $endpoint, 'p256dh' => $p256dh, 'auth' => $auth, 'last_seen_at' => now()],
        );

        $keep = WebPushSubscription::where('user_id', $user->id)
            ->orderByDesc('last_seen_at')->orderByDesc('id')
            ->limit(WebPushSubscription::MAX_PER_USER)->pluck('id');
        WebPushSubscription::where('user_id', $user->id)->whereNotIn('id', $keep)->delete();

        return $subscription;
    }

    public function unsubscribe(User $user, string $endpoint): void
    {
        WebPushSubscription::where('user_id', $user->id)
            ->where('endpoint_hash', WebPushSubscription::hashOf($endpoint))
            ->delete();
    }

    /**
     * @param  array<int>  $userIds
     * @return int number of messages the push services accepted
     */
    public function sendToUsers(array $userIds, string $title, string $body, string $type, array $data = []): int
    {
        $subscriptions = empty($userIds) ? collect() : WebPushSubscription::whereIn('user_id', array_unique($userIds))->get();
        if ($subscriptions->isEmpty()) {
            return 0;
        }

        $message = $this->message($title, $body, $type, $data);
        $isLive = AppNotification::channelFor($type, $data) === 'live';
        $sent = 0;
        foreach ($subscriptions->chunk(self::AT_ONCE) as $batch) {
            $requests = [];
            foreach ($batch as $subscription) {
                try {
                    $requests[$subscription->id] = [
                        'to' => $subscription->endpoint,
                        'headers' => [
                            'Authorization' => $this->authorization($subscription->endpoint),
                            'Content-Encoding' => 'aes128gcm',
                            'TTL' => $isLive ? '900' : '86400',
                            'Urgency' => $isLive ? 'high' : 'normal',
                        ],
                        'body' => WebPushCrypto::encrypt($message, $subscription->p256dh, $subscription->auth),
                    ];
                } catch (\Throwable $e) {
                    Log::warning('Web push not prepared: '.$e->getMessage());
                }
            }

            $answers = Http::pool(function (Pool $pool) use ($requests) {
                foreach ($requests as $id => $request) {
                    $pool->as((string) $id)
                        ->withHeaders($request['headers'])
                        ->withoutRedirecting()
                        ->timeout((int) config('notifications.fcm.timeout', 10))
                        ->withBody($request['body'], 'application/octet-stream')
                        ->post($request['to']);
                }
            });

            foreach (array_keys($requests) as $id) {
                $sent += (int) $this->accepted($answers[(string) $id] ?? null, $id);
            }
        }

        return $sent;
    }

    private function accepted(mixed $response, int $subscriptionId): bool
    {
        if (! $response instanceof Response) {
            // Without the address: it belongs to one person's device.
            $reason = $response instanceof \Throwable ? preg_replace('#https?://\S+#', '…', $response->getMessage()) : 'no answer';
            Log::warning('Web push failed: '.$reason);

            return false;
        }
        if ($response->successful()) {
            return true;
        }
        // The browser withdrew its permission or the app was removed from the home screen.
        if (in_array($response->status(), [404, 410], true)) {
            WebPushSubscription::whereKey($subscriptionId)->delete();

            return false;
        }
        Log::warning('Web push rejected', ['status' => $response->status(), 'answer' => mb_substr($response->body(), 0, 200)]);

        return false;
    }

    /** What mobile/web/push-sw.js reads. Push services refuse more than 4 KB. */
    private function message(string $title, string $body, string $type, array $data): string
    {
        return json_encode([
            'title' => mb_substr($title, 0, 120),
            'body' => mb_substr($body, 0, 400),
            // Same tag = a newer alert about the same session replaces the old one.
            'tag' => ! empty($data['session_id']) ? 'session_'.$data['session_id'] : 'n_'.($data['notification_id'] ?? uniqid()),
            'live' => AppNotification::channelFor($type, $data) === 'live',
            'data' => array_filter(PushPayload::data($type, $data), fn (string $v) => strlen($v) <= 120),
        ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_INVALID_UTF8_SUBSTITUTE);
    }

    private function authorization(string $endpoint): string
    {
        $audience = 'https://'.parse_url($endpoint, PHP_URL_HOST);
        $token = WebPushCrypto::token($audience, (string) config('notifications.web_push.subject'), time() + 12 * 3600, $this->privateKey());

        return 'vapid t='.$token.', k='.$this->publicKey();
    }

    /**
     * The server's own key: created once, the first time it is needed, and kept encrypted.
     * Changing it would silence every browser until its owner opens the app again.
     */
    private function privateKey(): string
    {
        if ($this->privateKey !== null) {
            return $this->privateKey;
        }

        $row = PlatformSetting::find(self::KEY_SETTING);
        if ($row === null) {
            try {
                $row = PlatformSetting::create([
                    'key' => self::KEY_SETTING,
                    'value' => ['v' => Crypt::encryptString(WebPushCrypto::newPrivateKey())],
                ]);
            } catch (UniqueConstraintViolationException) {
                $row = PlatformSetting::findOrFail(self::KEY_SETTING); // another request was first
            }
        }

        try {
            return $this->privateKey = Crypt::decryptString($row->value['v']);
        } catch (DecryptException) {
            // APP_KEY was replaced: start again with a new key, the app renews each browser when it is opened.
            $this->privateKey = WebPushCrypto::newPrivateKey();
            $row->update(['value' => ['v' => Crypt::encryptString($this->privateKey)]]);

            return $this->privateKey;
        }
    }
}
