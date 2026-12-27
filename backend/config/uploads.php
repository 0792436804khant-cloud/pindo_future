<?php

/** Limits that keep the uploads volume usable for everybody. */
return [
    // Videos and documents are refused below this much free space, so that receipts, identity
    // cards and the daily database backup always find room.
    'reserved_mb' => (int) env('UPLOADS_RESERVED_MB', 600),

    // The administration is warned from this much use of the volume.
    'warn_percent' => 80,

    // Unfinished video uploads one teacher may have at the same time.
    'open_per_teacher' => 6,

    // An unfinished upload that received nothing for this long is removed.
    'abandoned_after_hours' => 48,
];
