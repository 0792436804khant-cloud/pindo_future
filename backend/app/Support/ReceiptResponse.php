<?php

namespace App\Support;

use App\Models\Order;
use Illuminate\Http\JsonResponse;

/** The answer to the app after a payment receipt was sent, whatever was paid for. */
class ReceiptResponse
{
    public static function sent(Order $order): JsonResponse
    {
        return response()->json([
            'status' => 'success',
            'message' => 'تم رفع الوصل بنجاح وإرسال الطلب إلى لوحة التحقق. سيتم التفعيل فور المصادقة.',
            'data' => [
                'order_id' => $order->id,
                'order_number' => $order->order_number,
                'receipt_number' => $order->receipt_number,
                'status' => $order->status,
                'amount' => (float) $order->amount,
                'payment_method' => $order->payment_method,
                'package_type' => $order->package_type,
                'product_name' => $order->productLabel(),
                'review_due_at' => $order->review_due_at?->toIso8601String(),
                'receipt_image_url' => $order->receiptViewUrl(),
            ],
        ], 201);
    }
}
