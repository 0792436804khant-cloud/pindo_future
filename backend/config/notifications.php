<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Display timezone
    |--------------------------------------------------------------------------
    | Datetimes are stored in UTC. Every time written inside a notification text
    | is converted to this zone so it matches what users see in the app.
    */
    'display_timezone' => env('NOTIFICATIONS_DISPLAY_TIMEZONE', 'Africa/Algiers'),

    /*
    |--------------------------------------------------------------------------
    | Firebase Cloud Messaging (HTTP v1)
    |--------------------------------------------------------------------------
    | FIREBASE_CREDENTIALS holds the Firebase service-account JSON, either raw or
    | base64-encoded (easier to paste in Railway). Without it, push delivery is
    | disabled and notifications stay in-app only.
    */
    'fcm' => [
        'credentials' => env('FIREBASE_CREDENTIALS'),
        'timeout' => (int) env('FIREBASE_HTTP_TIMEOUT', 10),
    ],

    /*
    |--------------------------------------------------------------------------
    | Web push (iPhone home-screen app and browsers)
    |--------------------------------------------------------------------------
    | Needs no account and no key to set: the server creates its own key once.
    | The subject tells Apple/Google/Mozilla who is sending (an https address).
    */
    'web_push' => [
        'subject' => env('WEB_PUSH_SUBJECT', 'https://pindofuture.com'),
    ],

    /*
    |--------------------------------------------------------------------------
    | Android notification channels
    |--------------------------------------------------------------------------
    | Must match the channels created by the mobile app
    | (mobile/lib/core/notifications/notification_channels.dart).
    */
    'channels' => [
        'live' => ['id' => 'pindo_live', 'sound' => 'live_alert'],
        'sessions' => ['id' => 'pindo_sessions', 'sound' => 'default'],
        'general' => ['id' => 'pindo_general', 'sound' => 'default'],
    ],

    // Unread session notifications older than this after the session ended are retired.
    'retire_grace_minutes' => (int) env('NOTIFICATIONS_RETIRE_GRACE_MINUTES', 30),
];
