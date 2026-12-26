<?php

namespace App\Services\Payments;

use App\Models\Order;
use App\Services\Admin\ReceiptReviewService;
use App\Support\PostalAccount;

/**
 * Compares what the student wrote with the order and with the other receipts. It only points at
 * what to look at: the decision stays with the person who sees the receipt and the bank account.
 */
class ReceiptChecks
{
    /** To verify before accepting. */
    public const PROBLEM = 'problem';

    /** Worth knowing; often normal. */
    public const NOTICE = 'notice';

    private const OLD_TRANSFER_DAYS = 15;

    public function __construct(
        private readonly PlatformAccount $account,
        private readonly ReceiptReviewService $review,
    ) {}

    /** @return list<array{level: string, text: string}> problems first */
    public function all(Order $order): array
    {
        return [...$this->problems($order), ...$this->notices($order)];
    }

    /** @return list<array{level: string, text: string}> */
    public function problems(Order $order): array
    {
        $found = [];
        $due = (float) $order->amount;
        $paid = $order->paid_amount === null ? null : (float) $order->paid_amount;
        if ($paid !== null && $paid <= $due - 1) {
            $found[] = 'المبلغ المدفوع أقل من السعر بـ ' . self::dzd($due - $paid) . ': دفع ' . self::dzd($paid) . ' والسعر ' . self::dzd($due) . '.';
        }

        foreach ($this->review->duplicatesOf($order)->groupBy(fn (Order $o) => $this->review->matchLabel($order, $o)) as $match => $orders) {
            $found[] = "{$match} في طلب آخر: " . $orders->map(fn (Order $o) => "{$o->order_number} ({$o->user?->name})")->take(3)->implode('، ') . '.';
        }

        $shown = $order->destination_account;
        if ($shown !== null && $shown !== $this->account->rip()) {
            $found[] = 'أرسل المال إلى حساب غير حساب المنصة الحالي: ' . PostalAccount::format($shown) . '. ابحث عن الدفعة في ذلك الحساب.';
        } elseif ($shown === null && ! $this->account->isTheOriginal()) {
            $found[] = 'أُرسل من نسخة قديمة من التطبيق تعرض حساب المنصة الأول. تأكد في أي حساب وصل المال.';
        }

        if ($order->transfer_date && $order->created_at && $order->transfer_date->diffInDays($order->created_at) > self::OLD_TRANSFER_DAYS) {
            $found[] = 'التحويل قديم: ' . $order->transfer_date->format('Y-m-d') . '. تأكد أنه لم يُستعمل من قبل.';
        }

        return array_map(fn (string $text) => ['level' => self::PROBLEM, 'text' => $text], $found);
    }

    /** @return list<array{level: string, text: string}> */
    private function notices(Order $order): array
    {
        $found = [];
        if ($order->paid_amount !== null && (float) $order->paid_amount >= (float) $order->amount + 1) {
            $found[] = 'المبلغ المدفوع أكثر من السعر بـ ' . self::dzd((float) $order->paid_amount - (float) $order->amount) . '.';
        }
        if ($order->sender_account !== null && PostalAccount::parse($order->sender_account)?->keyMatches === false) {
            $found[] = 'مفتاح RIP المرسل لا يوافق الرقم: يبدو أن في الرقم خطأ كتابة. قارنه بالصورة.';
        }

        if ($order->sender_account !== null) {
            $others = Order::with('user:id,name')->where('sender_account', $order->sender_account)
                ->where('user_id', '!=', $order->user_id)->latest('id')->limit(50)->get()->pluck('user.name')->filter()->unique();
            if ($others->isNotEmpty()) {
                $found[] = 'نفس حساب المرسل دفع لتلاميذ آخرين: ' . $others->take(4)->implode('، ') . '. هذا عادي إن كانوا إخوة.';
            }

            $before = Order::where('user_id', $order->user_id)->where('id', '<', $order->id)->where('status', Order::STATUS_COMPLETED)
                ->whereNotNull('sender_account')->latest('id')->first();
            if ($before && $before->sender_account !== $order->sender_account && ($before->sender_ccp === null || $before->sender_ccp !== $order->sender_ccp)) {
                $found[] = 'دفع هذه المرة من حساب آخر. حسابه في آخر دفعة: ' . PostalAccount::format($before->sender_account) . ($before->sender_name ? " ({$before->sender_name})" : '') . '.';
            }
        } elseif ($order->paid_amount === null) {
            $found[] = 'لم يكتب التلميذ تفاصيل التحويل (نسخة قديمة من التطبيق). راجع الصورة وحدها.';
        }

        return array_map(fn (string $text) => ['level' => self::NOTICE, 'text' => $text], $found);
    }

    private static function dzd(float $amount): string
    {
        return number_format($amount, 0, '.', "\u{00A0}") . ' دج';
    }
}
