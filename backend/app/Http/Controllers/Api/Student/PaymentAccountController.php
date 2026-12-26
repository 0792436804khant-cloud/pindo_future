<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Services\Admin\PlatformSettings;
use App\Services\Payments\PlatformAccount;
use Illuminate\Http\JsonResponse;

/** The account to pay into, asked for each time the payment sheet opens. */
class PaymentAccountController extends Controller
{
    public function __invoke(PlatformAccount $account, PlatformSettings $settings): JsonResponse
    {
        return response()->json([
            'status' => 'success',
            'data' => $account->current() + ['review_eta_hours' => $settings->int('payments.review_eta_hours')],
        ]);
    }
}
