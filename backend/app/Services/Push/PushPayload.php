<?php

namespace App\Services\Push;

use App\Models\AppNotification;

/** The routing data the app receives with every push, the same on Android, iPhone and browsers. */
class PushPayload
{
    /** @return array<string, string> */
    public static function data(string $type, array $data): array
    {
        $payload = [
            'type' => $type,
            'channel' => (string) config('notifications.channels.'.AppNotification::channelFor($type, $data).'.id'),
        ];
        foreach ($data as $key => $value) {
            if ($value === null || is_array($value) || is_object($value)) {
                continue;
            }
            $payload[(string) $key] = is_bool($value) ? ($value ? '1' : '0') : (string) $value;
        }

        return $payload;
    }
}
