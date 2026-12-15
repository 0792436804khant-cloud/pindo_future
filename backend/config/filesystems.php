<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Default Filesystem Disk
    |--------------------------------------------------------------------------
    */

    'default' => env('FILESYSTEM_DISK', 'public'),
    // Recordings go to the object storage (Hetzner / Cloudflare R2, disk "s3") as soon as its keys
    // are set; RECORDINGS_DISK=public keeps them on the server volume even then.
    'recordings_disk' => env('RECORDINGS_DISK'),

    /*
    |--------------------------------------------------------------------------
    | Filesystem Disks
    |--------------------------------------------------------------------------
    */

    'disks' => [

        'local' => [
            'driver' => 'local',
            'root' => storage_path('app/private'),
            'serve' => true,
            'throw' => false,
        ],

        'public' => [
            'driver' => 'local',
            'root' => env('RAILWAY_VOLUME_MOUNT_PATH', storage_path('app/public')),
            'url' => env('APP_URL') . '/storage',
            'visibility' => 'public',
            'throw' => false,
        ],

        'recordings' => [
            'driver' => 'local',
            'root' => rtrim(env('RAILWAY_VOLUME_MOUNT_PATH', storage_path('app/public')), '/') . '/recordings',
            'visibility' => 'private',
            'throw' => false,
        ],

        's3' => [
            'driver' => 's3',
            'key' => env('AWS_ACCESS_KEY_ID'),
            'secret' => env('AWS_SECRET_ACCESS_KEY'),
            'region' => env('AWS_DEFAULT_REGION', 'us-east-1'),
            'bucket' => env('AWS_BUCKET'),
            'url' => env('AWS_URL'),
            'endpoint' => env('AWS_ENDPOINT'),
            // The AWS SDK refuses anything but a real bool (a pasted "\tfalse" broke the whole disk).
            'use_path_style_endpoint' => filter_var(trim((string) env('AWS_USE_PATH_STYLE_ENDPOINT', 'false')), FILTER_VALIDATE_BOOLEAN),
            // S3-compatible providers (Hetzner Object Storage, R2, B2) reject the extra checksums the
            // AWS SDK adds by default; send them only when an operation requires them.
            'request_checksum_calculation' => 'when_required',
            'response_checksum_validation' => 'when_required',
            'throw' => false,
        ],

    ],

    /*
    |--------------------------------------------------------------------------
    | Symbolic Links
    |--------------------------------------------------------------------------
    */

    'links' => [
        public_path('storage') => env('RAILWAY_VOLUME_MOUNT_PATH', storage_path('app/public')),
    ],

];
