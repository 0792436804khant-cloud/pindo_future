<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Video & Audio Streaming SFU Provider
    |--------------------------------------------------------------------------
    |
    | Pindo Future delegates WebRTC media routing to external SFU clusters.
    | Laravel manages cryptographic access tokens and session permissions.
    |
    */

    'provider' => env('SFU_PROVIDER', 'livekit'),

    'livekit' => [
        // Dev defaults match the local docker-compose LiveKit (--dev). In production they are
        // intentionally empty: tokens are refused until real credentials are configured, so a
        // missing env var can never fall back to a publicly known signing secret.
        'url' => env('LIVEKIT_URL', env('APP_ENV') === 'production' ? null : 'ws://127.0.0.1:7880'),
        'api_key' => env('LIVEKIT_API_KEY', env('APP_ENV') === 'production' ? null : 'devkey_pindo_future'),
        'api_secret' => env('LIVEKIT_API_SECRET', env('APP_ENV') === 'production' ? null : 'secret_pindo_future_webrtc_cluster_key_123'),
        'token_ttl' => (int) env('LIVEKIT_TOKEN_TTL', 32400), // 9 hours in seconds (supports 4-5+ hour marathon classes)
    ],

    /*
    |--------------------------------------------------------------------------
    | Our own media servers
    |--------------------------------------------------------------------------
    | Servers added in the control center (/control/media-servers) share the live classes; the one
    | above is then only used when none of them works.
    */
    'servers' => [
        'check_every_seconds' => 5,
        'check_timeout_seconds' => 3,
        // The apps repair their own connection for about 40 seconds. Giving up on a server sooner
        // could send half a class elsewhere while the other half comes back.
        'down_after_failures' => 3,
        'down_after_seconds' => 30,
        // Places held by a class without a cohort or a course, so without a list of students.
        'open_class_seats' => (int) env('MEDIA_OPEN_CLASS_SEATS', 30),
    ],

    /*
    |--------------------------------------------------------------------------
    | Server-side recording (LiveKit Egress)
    |--------------------------------------------------------------------------
    | LiveKit records the class in a hidden browser that opens our web app's recorder page
    | (camera, shared screen and whiteboard, like a student sees it) and uploads one MP4 to the
    | object storage (disk "s3"). Without the storage keys, classes are recorded on the
    | teacher's device as before.
    */
    'recording' => [
        'server' => (bool) env('LIVEKIT_SERVER_RECORDING', true),
        // LiveKit adds `url`, `token` and `layout` to this address.
        'template_url' => env('LIVEKIT_RECORDING_TEMPLATE_URL', rtrim((string) env('APP_URL', 'http://localhost:8000'), '/') . '/app/?recorder=1'),
        'width' => 1280,
        'height' => 720,
        'framerate' => 30,
        'video_kbps' => 2000,
        'audio_kbps' => 96,
        'folder' => 'recordings/live',
    ],

    /*
    |--------------------------------------------------------------------------
    | Speaking mode
    |--------------------------------------------------------------------------
    | Students join listen-only. The teacher can let a few of them speak: the backend then
    | allows their microphone through LiveKit's UpdateParticipant.
    */
    'speaking' => [
        // Students whose microphone may be open at the same time.
        'max_open_mics' => (int) env('SPEAKING_MAX_OPEN_MICS', 6),
        // Above this many students in the room, "open all mics" is refused (single mics still work).
        'open_all_max_students' => (int) env('SPEAKING_OPEN_ALL_MAX_STUDENTS', 30),
    ],

    /*
    |--------------------------------------------------------------------------
    | Educational Streaming Policy
    |--------------------------------------------------------------------------
    */
    // Prioritize H.264 / VP8 first so every browser & mobile device decodes remote
    // teacher video reliably (avoids H.265/AV1 black-screen decode gaps across mixed Web/iOS clients).
    'codec_priority' => ['h264', 'vp8', 'vp9', 'av1', 'h265'],

    // Only read by app versions up to 1.0.11, which switched a 4K or 1080p camera on by themselves
    // above these speeds and froze the class. Out of reach on purpose: they now start at 720p.
    'thresholds' => [
        'min_upload_mbps_for_4k' => 1000.0,
        'min_upload_mbps_for_1080' => 1000.0,
    ],

    'abr_layers' => ['1080p', '720p', '360p'],

    // Same values as LiveStreamQualityPreset in the app.
    'profiles' => [
        'high_hd' => [
            'camera' => ['width' => 1280, 'height' => 720, 'fps' => 30, 'max_bitrate_kbps' => 1500],
            'screen_share' => ['width' => 1920, 'height' => 1080, 'fps' => 15, 'max_bitrate_kbps' => 2000],
        ],
        'balanced' => [
            'camera' => ['width' => 854, 'height' => 480, 'fps' => 24, 'max_bitrate_kbps' => 600],
            'screen_share' => ['width' => 1920, 'height' => 1080, 'fps' => 10, 'max_bitrate_kbps' => 1200],
        ],
        'data_saver' => [
            'camera' => ['width' => 640, 'height' => 360, 'fps' => 20, 'max_bitrate_kbps' => 350],
            'screen_share' => ['width' => 1280, 'height' => 720, 'fps' => 5, 'max_bitrate_kbps' => 500],
        ],
    ],

    'hls_cdn' => [
        'provider' => env('HLS_CDN_PROVIDER', null), // cloudflare_stream | mux | aws_ivs
        'cloudflare_account_id' => env('CLOUDFLARE_ACCOUNT_ID'),
        'cloudflare_stream_token' => env('CLOUDFLARE_STREAM_TOKEN'),
        'mux_token_id' => env('MUX_TOKEN_ID'),
    ],

];
