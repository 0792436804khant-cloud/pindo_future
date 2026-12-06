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
    | Smart 4K Educational Streaming & ABR Policy
    |--------------------------------------------------------------------------
    */
    // Prioritize H.264 / VP8 first so every browser & mobile device decodes remote
    // teacher video reliably (avoids H.265/AV1 black-screen decode gaps across mixed Web/iOS clients).
    'codec_priority' => ['h264', 'vp8', 'vp9', 'av1', 'h265'],

    'thresholds' => [
        'min_upload_mbps_for_4k' => (float) env('STREAM_MIN_UPLOAD_4K_MBPS', 15.0),
        'min_upload_mbps_for_1080' => (float) env('STREAM_MIN_UPLOAD_1080_MBPS', 6.0),
        'min_upload_mbps_for_720' => (float) env('STREAM_MIN_UPLOAD_720_MBPS', 2.5),
    ],

    'abr_layers' => ['2160p', '1080p', '720p', '480p'],

    'profiles' => [
        'smart_4k' => [
            'camera' => ['width' => 1280, 'height' => 720, 'fps' => 30, 'max_bitrate_kbps' => 1500],
            'screen_share' => ['width' => 3840, 'height' => 2160, 'fps' => 15, 'max_bitrate_kbps' => 12000],
        ],
        'full_4k' => [
            'camera' => ['width' => 3840, 'height' => 2160, 'fps' => 30, 'max_bitrate_kbps' => 15000, 'min_bitrate_kbps' => 12000, 'ceiling_kbps' => 18000],
            'screen_share' => ['width' => 3840, 'height' => 2160, 'fps' => 15, 'max_bitrate_kbps' => 12000],
        ],
        'ultra_max' => [
            'camera' => ['width' => 1920, 'height' => 1080, 'fps' => 30, 'max_bitrate_kbps' => 3200],
            'screen_share' => ['width' => 1920, 'height' => 1080, 'fps' => 15, 'max_bitrate_kbps' => 3000],
        ],
        'high_hd' => [
            'camera' => ['width' => 1280, 'height' => 720, 'fps' => 30, 'max_bitrate_kbps' => 1500],
            'screen_share' => ['width' => 1920, 'height' => 1080, 'fps' => 15, 'max_bitrate_kbps' => 2500],
        ],
        'data_saver' => [
            'camera' => ['width' => 854, 'height' => 480, 'fps' => 24, 'max_bitrate_kbps' => 750],
            'screen_share' => ['width' => 1280, 'height' => 720, 'fps' => 15, 'max_bitrate_kbps' => 1200],
        ],
    ],

    'hls_cdn' => [
        'provider' => env('HLS_CDN_PROVIDER', null), // cloudflare_stream | mux | aws_ivs
        'cloudflare_account_id' => env('CLOUDFLARE_ACCOUNT_ID'),
        'cloudflare_stream_token' => env('CLOUDFLARE_STREAM_TOKEN'),
        'mux_token_id' => env('MUX_TOKEN_ID'),
    ],

];
