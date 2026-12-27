<?php

namespace App\Services\Payments;

use App\Models\AppNotification;
use App\Models\Order;
use App\Models\SupportCase;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Services\CacheManagerService;

/**
 * What happens to the teacher's (or institution's) money when a receipt is disputed. Nothing is
 * erased: a refund is a second line with negative amounts, so the balance stays explainable and
 * money already withdrawn is taken from the next earnings.
 */
class EarningLedger
{
    public function __construct(private readonly CacheManagerService $cache) {}

    /** Money of the order that was not withdrawn yet waits for the answer to the complaint. */
    public function hold(Order $order): void
    {
        $held = TeacherEarning::where('order_id', $order->id)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->where('net_amount', '>', 0)
            ->update(['status' => TeacherEarning::STATUS_HELD]);
        if ($held > 0) {
            $this->tell($order, 'earning_held', 'مبلغ معلّق مؤقتاً ⏸️',
                "اشتكى تلميذ من دفع الطلب {$order->order_number}. يبقى ربح هذا الطلب معلّقاً حتى تجيب الإدارة، وباقي رصيدك متاح كالعادة.");
        }
    }

    public function release(Order $order, bool $tell = true): void
    {
        $released = TeacherEarning::where('order_id', $order->id)
            ->where('status', TeacherEarning::STATUS_HELD)
            ->update(['status' => TeacherEarning::STATUS_AVAILABLE]);
        if ($released > 0 && $tell) {
            $this->tell($order, 'earning_released', 'المبلغ المعلّق صار متاحاً ✅',
                "انتهت الشكوى على الطلب {$order->order_number}، وعاد ربحه إلى رصيدك المتاح.");
        }
    }

    /**
     * Takes back a share (0 to 1) of what the order brought, from the teacher and from the
     * platform's commission alike.
     *
     * @return float what the teacher or institution gives back
     */
    public function reverse(Order $order, float $share): float
    {
        $lines = TeacherEarning::where('order_id', $order->id)->orderBy('id')->lockForUpdate()->get();
        $first = $lines->first();
        if (! $first || $share <= 0) {
            return 0.0;
        }

        $line = $first->replicate(['payout_id']);
        // Withdrawals split a line in two; earlier refunds are negative lines and do not count.
        $earned = $lines->filter(fn (TeacherEarning $e) => (float) $e->net_amount > 0);
        foreach (['live_gross_amount', 'library_gross_amount', 'live_platform_fee', 'library_platform_fee', 'gross_amount', 'platform_fee', 'net_amount'] as $column) {
            $line->{$column} = -round((float) $earned->sum(fn (TeacherEarning $e) => (float) $e->{$column}) * min(1, $share), 2);
        }
        $line->status = TeacherEarning::STATUS_AVAILABLE;
        $line->save();

        $back = -(float) $line->net_amount;
        $this->tell($order, 'earning_refunded', 'أُرجع مال لتلميذ',
            "أرجعت الإدارة مال الطلب {$order->order_number} إلى صاحبه، فخُصم {$this->plain($back)} دج من رصيدك.");

        return $back;
    }

    /** An order with an open complaint inside a withdrawal request, if any. */
    public function disputedOrderIn(TeacherPayout $payout): ?Order
    {
        return Order::whereIn('id', TeacherEarning::where('payout_id', $payout->id)->select('order_id'))
            ->whereHas('supportCases', fn ($q) => $q->open())
            ->first();
    }

    /** Money given back to the balance by a refused withdrawal waits again if a complaint is open. */
    public function holdDisputedOf(int $teacherId): void
    {
        TeacherEarning::where('teacher_id', $teacherId)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->where('net_amount', '>', 0)
            ->whereIn('order_id', SupportCase::open()->whereNotNull('order_id')->select('order_id'))
            ->update(['status' => TeacherEarning::STATUS_HELD]);
    }

    private function tell(Order $order, string $type, string $title, string $body): void
    {
        $teacherId = TeacherEarning::where('order_id', $order->id)->value('teacher_id');
        if (! $teacherId) {
            return;
        }
        AppNotification::create([
            'user_id' => $teacherId,
            'type' => $type,
            'title' => $title,
            'body' => $body,
            'data' => ['order_id' => $order->id],
        ]);
        $this->cache->invalidateTeacher($teacherId);
    }

    private function plain(float $amount): string
    {
        return rtrim(rtrim(number_format($amount, 2, '.', ''), '0'), '.');
    }
}
