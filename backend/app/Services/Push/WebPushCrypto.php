<?php

namespace App\Services\Push;

/**
 * The cryptography of standard web push, with openssl only: message encryption (RFC 8291,
 * aes128gcm) and the server's signature (RFC 8292, VAPID). Tested against the RFC's own example.
 */
class WebPushCrypto
{
    private const RECORD_SIZE = 4096;

    /** A new P-256 private key: 32 random bytes, base64url. */
    public static function newPrivateKey(): string
    {
        do {
            $secret = random_bytes(32);
        } while (self::load($secret) === null);

        return self::encode($secret);
    }

    /** The public point (65 bytes, base64url) of a private key. */
    public static function publicKeyOf(string $privateKey): string
    {
        return self::encode(self::publicPoint(self::load(self::decode($privateKey))));
    }

    /** Whether a browser's key is a real point of the curve, so encryption with it can work. */
    public static function isValidPublicKey(string $publicKey): bool
    {
        $point = self::decode($publicKey);

        return strlen($point) === 65 && $point[0] === "\x04" && self::loadPublic($point) !== null;
    }

    /**
     * Encrypts a message only that browser can read. The key and salt are given in tests only:
     * every real message uses its own.
     */
    public static function encrypt(string $message, string $p256dh, string $auth, ?string $privateKey = null, ?string $salt = null): string
    {
        $browserPoint = self::decode($p256dh);
        $browserKey = self::loadPublic($browserPoint);
        $ownKey = self::load(self::decode($privateKey ?? self::newPrivateKey()));
        if ($browserKey === null || $ownKey === null) {
            throw new \RuntimeException('Web push: invalid key.');
        }
        $ownPoint = self::publicPoint($ownKey);
        $salt ??= random_bytes(16);

        $shared = openssl_pkey_derive($browserKey, $ownKey, 32);
        if ($shared === false) {
            throw new \RuntimeException('Web push: key agreement failed.');
        }

        $ikm = hash_hkdf('sha256', $shared, 32, "WebPush: info\0".$browserPoint.$ownPoint, self::decode($auth));
        $contentKey = hash_hkdf('sha256', $ikm, 16, "Content-Encoding: aes128gcm\0", $salt);
        $nonce = hash_hkdf('sha256', $ikm, 12, "Content-Encoding: nonce\0", $salt);

        // 0x02 marks the last (here the only) record.
        $sealed = openssl_encrypt($message."\x02", 'aes-128-gcm', $contentKey, OPENSSL_RAW_DATA, $nonce, $tag);
        if ($sealed === false) {
            throw new \RuntimeException('Web push: encryption failed.');
        }

        return $salt.pack('N', self::RECORD_SIZE).chr(strlen($ownPoint)).$ownPoint.$sealed.$tag;
    }

    /** The signed token that proves to the push service which server is sending. */
    public static function token(string $audience, string $subject, int $expiresAt, string $privateKey): string
    {
        $input = self::encode(json_encode(['typ' => 'JWT', 'alg' => 'ES256'])).'.'
            .self::encode(json_encode(['aud' => $audience, 'exp' => $expiresAt, 'sub' => $subject], JSON_UNESCAPED_SLASHES));

        $key = self::load(self::decode($privateKey));
        if ($key === null || ! openssl_sign($input, $der, $key, OPENSSL_ALGO_SHA256)) {
            throw new \RuntimeException('Web push: could not sign.');
        }

        return $input.'.'.self::encode(self::rawSignature($der));
    }

    public static function encode(string $bytes): string
    {
        return rtrim(strtr(base64_encode($bytes), '+/', '-_'), '=');
    }

    public static function decode(string $text): string
    {
        return (string) base64_decode(strtr(rtrim($text, '='), '-_', '+/'));
    }

    private static function load(string $secret): ?\OpenSSLAsymmetricKey
    {
        if (strlen($secret) !== 32) {
            return null;
        }
        // SEC1 private key on prime256v1; openssl works out the public point itself.
        $der = hex2bin('30310201010420').$secret.hex2bin('a00a06082a8648ce3d030107');

        return openssl_pkey_get_private(self::pem($der, 'EC PRIVATE KEY')) ?: null;
    }

    private static function loadPublic(string $point): ?\OpenSSLAsymmetricKey
    {
        $der = hex2bin('3059301306072a8648ce3d020106082a8648ce3d030107034200').$point;

        return openssl_pkey_get_public(self::pem($der, 'PUBLIC KEY')) ?: null;
    }

    private static function pem(string $der, string $label): string
    {
        return "-----BEGIN {$label}-----\n".chunk_split(base64_encode($der), 64, "\n")."-----END {$label}-----\n";
    }

    private static function publicPoint(\OpenSSLAsymmetricKey $key): string
    {
        $ec = openssl_pkey_get_details($key)['ec'];

        return "\x04".str_pad($ec['x'], 32, "\0", STR_PAD_LEFT).str_pad($ec['y'], 32, "\0", STR_PAD_LEFT);
    }

    /** openssl signs in DER; the web push standard wants the two numbers side by side, 32 bytes each. */
    private static function rawSignature(string $der): string
    {
        $rLength = ord($der[3]);
        $r = substr($der, 4, $rLength);
        $s = substr($der, 6 + $rLength, ord($der[5 + $rLength]));
        $fit = fn (string $n) => str_pad(ltrim($n, "\0"), 32, "\0", STR_PAD_LEFT);

        return $fit($r).$fit($s);
    }
}
