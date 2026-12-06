<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Card Payment Simulator
    |--------------------------------------------------------------------------
    |
    | The card checkout flow is a simulator (no real acquirer such as SATIM/CIB
    | is integrated). It must never run in production: it would accept any card
    | number and credit teachers with withdrawable earnings for money that was
    | never collected. Enable it only for local demos and automated tests.
    |
    */

    'card_simulator_enabled' => (bool) env('PAYMENTS_CARD_SIMULATOR_ENABLED', false),

    /*
    |--------------------------------------------------------------------------
    | Activation Vouchers
    |--------------------------------------------------------------------------
    |
    | Only codes issued by the platform are accepted. Provide them as a
    | comma-separated list in PAYMENT_VOUCHER_CODES (case-insensitive).
    | An empty list disables voucher redemption entirely.
    |
    */

    'voucher_codes' => array_values(array_filter(array_map(
        fn ($code) => strtoupper(trim($code)),
        explode(',', (string) env('PAYMENT_VOUCHER_CODES', ''))
    ))),

];
