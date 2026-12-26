<?php

namespace App\Services\Payments;

use App\Services\Admin\AdminActionException;
use Illuminate\Http\JsonResponse;

class ReceiptAlreadyPending extends AdminActionException
{
    public function __construct()
    {
        parent::__construct('لديك وصل قيد المراجعة لنفس الطلب. انتظر الرد عليه قبل إرسال وصل آخر.');
    }

    public function render(): JsonResponse
    {
        return response()->json(['status' => 'error', 'message' => $this->getMessage(), 'receipt_pending' => true], 422);
    }
}
