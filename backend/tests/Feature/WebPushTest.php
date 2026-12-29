<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Models\PlatformSetting;
use App\Models\User;
use App\Models\WebPushSubscription;
use App\Services\Push\WebPushCrypto;
use App\Services\Push\WebPushService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Str;
use Tests\TestCase;

class WebPushTest extends TestCase
{
    use RefreshDatabase;

    // The example of RFC 8291, appendix A.
    private const RFC_BROWSER_PRIVATE = 'q1dXpw3UpT5VOmu_cf_v6ih07Aems3njxI-JWgLcM94';
    private const RFC_BROWSER_PUBLIC = 'BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4';
    private const RFC_AUTH = 'BTBZMqHH6r4Tts7J_aSIgg';

    public function test_encryption_matches_the_example_of_the_standard(): void
    {
        $this->assertSame(self::RFC_BROWSER_PUBLIC, WebPushCrypto::publicKeyOf(self::RFC_BROWSER_PRIVATE));

        $sealed = WebPushCrypto::encrypt(
            'When I grow up, I want to be a watermelon',
            self::RFC_BROWSER_PUBLIC,
            self::RFC_AUTH,
            'yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw',
            WebPushCrypto::decode('DGv6ra1nlYgDCS1FRnbzlw'),
        );

        $this->assertSame(
            'DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6TlzAC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN',
            WebPushCrypto::encode($sealed),
        );
    }

    public function test_a_browser_registers_moves_between_accounts_and_unregisters(): void
    {
        $student = $this->person('student');
        $parent = $this->person('parent');
        $endpoint = 'https://web.push.apple.com/QAbc123';

        $this->getJson('/api/v1/devices/web-key')->assertUnauthorized();
        $key = $this->actingAs($student)->getJson('/api/v1/devices/web-key')->assertOk()->json('public_key');
        $this->assertTrue(WebPushCrypto::isValidPublicKey($key));
        $this->app->forgetInstance(WebPushService::class);
        $this->assertSame($key, $this->getJson('/api/v1/devices/web-key')->json('public_key'), 'the key never changes by itself');
        $this->assertStringNotContainsString('"v":"'.$key, json_encode(PlatformSetting::find('push.web_private_key')->value));

        $this->postJson('/api/v1/devices/web', $this->browser($endpoint))->assertCreated();
        $this->actingAs($parent)->postJson('/api/v1/devices/web', $this->browser($endpoint))->assertCreated();
        $this->assertSame($parent->id, WebPushSubscription::sole()->user_id);

        $this->actingAs($student)->postJson('/api/v1/devices/web/unregister', ['endpoint' => $endpoint])->assertOk();
        $this->assertSame(1, WebPushSubscription::count(), 'only its owner removes it');
        $this->actingAs($parent)->postJson('/api/v1/devices/web/unregister', ['endpoint' => $endpoint])->assertOk();
        $this->assertSame(0, WebPushSubscription::count());
    }

    public function test_the_server_only_accepts_addresses_of_real_push_services(): void
    {
        $student = $this->person('student');
        foreach ([
            'http://web.push.apple.com/x', 'https://127.0.0.1/x', 'https://evil.test/web.push.apple.com',
            'https://push.apple.com.evil.test/x', 'https://evilpush.apple.com/x', 'https://a@web.push.apple.com/x', 'https://web.push.apple.com:8443/x',
        ] as $address) {
            $this->actingAs($student)->postJson('/api/v1/devices/web', $this->browser($address))->assertStatus(422);
        }
        foreach ([
            'https://web.push.apple.com/x', 'https://fcm.googleapis.com/fcm/send/x',
            'https://updates.push.services.mozilla.com/wpush/v2/x', 'https://db5p.notify.windows.com/w/?token=x',
        ] as $address) {
            $this->assertTrue(WebPushService::isPushService($address), $address);
        }
        $this->postJson('/api/v1/devices/web', ['p256dh' => str_repeat('A', 87)] + $this->browser('https://web.push.apple.com/x'))->assertStatus(422);
        $this->postJson('/api/v1/devices/web', ['auth' => 'short'] + $this->browser('https://web.push.apple.com/x'))->assertStatus(422);
        $this->assertSame(0, WebPushSubscription::count());
    }

    public function test_every_notification_reaches_the_iphone_and_a_withdrawn_one_is_forgotten(): void
    {
        $student = $this->person('student');
        $push = app(WebPushService::class);
        $push->subscribe($student, 'https://web.push.apple.com/good', self::RFC_BROWSER_PUBLIC, self::RFC_AUTH);
        $push->subscribe($student, 'https://fcm.googleapis.com/fcm/send/gone', self::RFC_BROWSER_PUBLIC, self::RFC_AUTH);
        Http::fake([
            'web.push.apple.com/*' => Http::response('', 201),
            'fcm.googleapis.com/*' => Http::response('', 410),
        ]);

        // Firebase is not configured here: the iPhone does not depend on it.
        AppNotification::create([
            'user_id' => $student->id, 'type' => 'support_case', 'title' => 'رسالة من الإدارة 💬',
            'body' => str_repeat('مرحبا ', 400), 'data' => ['case_id' => 7, 'case_type' => 'case'],
        ]);

        Http::assertSent(function ($request) use ($push) {
            if ($request->url() !== 'https://web.push.apple.com/good') {
                return false;
            }
            $this->assertSame('aes128gcm', $request->header('Content-Encoding')[0]);
            $this->assertLessThan(4096, strlen($request->body()));

            preg_match('/^vapid t=([^,]+), k=(.+)$/', $request->header('Authorization')[0], $m);
            $this->assertSame($push->publicKey(), $m[2]);
            [$head, $claims, $signature] = explode('.', $m[1]);
            $claimed = json_decode(WebPushCrypto::decode($claims), true);
            $this->assertSame('https://web.push.apple.com', $claimed['aud']);
            $this->assertSame('https://pindofuture.com', $claimed['sub']);
            $this->assertSame(64, strlen(WebPushCrypto::decode($signature)));
            $this->assertTrue($this->signatureIsValid("{$head}.{$claims}", WebPushCrypto::decode($signature), $m[2]));

            $message = json_decode($this->openAsBrowser($request->body()), true);
            $this->assertSame('رسالة من الإدارة 💬', $message['title']);
            $this->assertStringStartsWith('مرحبا', $message['body']);
            $this->assertFalse($message['live']);
            $this->assertSame('support_case', $message['data']['type']);
            $this->assertSame('7', $message['data']['case_id']);

            return true;
        });
        $this->assertSame(['https://web.push.apple.com/good'], WebPushSubscription::pluck('endpoint')->all());
    }

    private function openAsBrowser(string $sealed): string
    {
        $salt = substr($sealed, 0, 16);
        $serverPoint = substr($sealed, 21, 65);
        $cipher = substr($sealed, 86, -16);
        $private = openssl_pkey_get_private($this->pem(hex2bin('30310201010420').WebPushCrypto::decode(self::RFC_BROWSER_PRIVATE).hex2bin('a00a06082a8648ce3d030107'), 'EC PRIVATE KEY'));
        $shared = openssl_pkey_derive($this->publicKey($serverPoint), $private, 32);
        $ikm = hash_hkdf('sha256', $shared, 32, "WebPush: info\0".WebPushCrypto::decode(self::RFC_BROWSER_PUBLIC).$serverPoint, WebPushCrypto::decode(self::RFC_AUTH));
        $plain = openssl_decrypt($cipher, 'aes-128-gcm', hash_hkdf('sha256', $ikm, 16, "Content-Encoding: aes128gcm\0", $salt),
            OPENSSL_RAW_DATA, hash_hkdf('sha256', $ikm, 12, "Content-Encoding: nonce\0", $salt), substr($sealed, -16));
        $this->assertNotFalse($plain);

        return rtrim($plain, "\x02");
    }

    private function signatureIsValid(string $input, string $raw, string $publicKey): bool
    {
        $number = function (string $n) {
            $n = ltrim($n, "\0");
            $n = ord($n[0]) > 127 ? "\0".$n : $n;

            return "\x02".chr(strlen($n)).$n;
        };
        $both = $number(substr($raw, 0, 32)).$number(substr($raw, 32));

        return openssl_verify($input, "\x30".chr(strlen($both)).$both, $this->publicKey(WebPushCrypto::decode($publicKey)), OPENSSL_ALGO_SHA256) === 1;
    }

    private function publicKey(string $point): \OpenSSLAsymmetricKey
    {
        return openssl_pkey_get_public($this->pem(hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200').$point, 'PUBLIC KEY'));
    }

    private function pem(string $der, string $label): string
    {
        return "-----BEGIN {$label}-----\n".chunk_split(base64_encode($der), 64, "\n")."-----END {$label}-----\n";
    }

    private function browser(string $endpoint): array
    {
        return ['endpoint' => $endpoint, 'p256dh' => self::RFC_BROWSER_PUBLIC, 'auth' => self::RFC_AUTH];
    }

    private function person(string $role): User
    {
        return User::create([
            'name' => $role,
            'email' => 'p.'.Str::random(8).'@example.com',
            'password' => bcrypt('Password123!'),
            'role' => $role,
        ]);
    }
}
