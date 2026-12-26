<?php

// Everything else comes from the framework's own mail configuration.
return [

    // Railway blocks SMTP on small plans, so mail leaves through Resend's HTTPS API as soon as
    // RESEND_KEY is set. Without a key nothing is sent.
    'default' => env('MAIL_MAILER', env('RESEND_KEY') ? 'resend' : 'log'),

    'from' => [
        'address' => env('MAIL_FROM_ADDRESS', 'no-reply@pindofuture.com'),
        'name' => env('MAIL_FROM_NAME', 'Pindo Future'),
    ],

];
