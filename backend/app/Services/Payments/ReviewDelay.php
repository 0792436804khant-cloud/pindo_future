<?php

namespace App\Services\Payments;

use App\Models\Order;
use App\Models\SupportCase;
use Illuminate\Support\Carbon;

/** Time the student lost waiting for us, given back as days when the receipt is approved. */
class ReviewDelay
{
    public const MAX_DAYS = 30;

    /**
     * Whole days, rounded up: what passed after the promised time and, when a rejection turns out
     * to be wrong, everything since the student complained about it.
     */
    public function days(Order $order, ?SupportCase $case = null): int
    {
        // An extra session has its own date: more days would not change anything.
        if ($order->review_due_at === null || $order->package_type === Order::PRODUCT_EXTRA_SESSION) {
            return 0;
        }

        $rejected = $order->status === Order::STATUS_FAILED;
        $answered = $rejected ? ($order->decided_at ?? now()) : now();
        $seconds = $this->between($order->review_due_at, $answered);
        if ($rejected && $case) {
            $seconds += $this->between($case->created_at, now());
        }

        return min(self::MAX_DAYS, (int) ceil($seconds / 86400));
    }

    /** Whole days between the promised time and our first answer, whatever was given back since. */
    public function lateDays(Order $order): int
    {
        if ($order->review_due_at === null || $order->package_type === Order::PRODUCT_EXTRA_SESSION) {
            return 0;
        }

        return (int) ceil($this->between($order->review_due_at, $order->decided_at ?? now()) / 86400);
    }

    private function between(Carbon $from, Carbon $to): float
    {
        return max(0, $from->diffInSeconds($to, false));
    }
}
