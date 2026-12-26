<?php

namespace App\Services\Payments;

use App\Models\AppNotification;
use App\Models\Order;
use App\Models\Role;
use App\Models\User;
use App\Services\Admin\PlatformSettings;
use Illuminate\Support\Carbon;

/** The order in which receipts are answered, and the promise made to the student about when. */
class ReceiptQueue
{
    /** Staff are told this long before the deadline (or in its last quarter when it is short). */
    private const ALERT_HOURS = 4;

    private const SOONEST_MINUTES = 15;

    public function __construct(private readonly PlatformSettings $settings) {}

    /** An extra session is worth nothing once it started: its receipt is due by then. */
    public function dueAt(PaidProduct $product): Carbon
    {
        $due = now()->addHours($this->settings->int('payments.review_eta_hours'));
        $starts = $product->type === Order::PRODUCT_EXTRA_SESSION ? $product->session?->scheduled_at : null;

        return $starts ? $due->min($starts->max(now()->addMinutes(self::SOONEST_MINUTES))) : $due;
    }

    /**
     * The receipt to answer first: the one whose deadline is nearest. After another one, the
     * following in line, then back to the start for those skipped or arrived in between.
     */
    public function next(?Order $after = null): ?Order
    {
        $line = fn () => Order::awaitingReview()->when($after, fn ($q) => $q->whereKeyNot($after->id))->orderBy('review_due_at')->orderBy('id');
        $following = $after?->review_due_at
            ? $line()->where(fn ($q) => $q->where('review_due_at', '>', $after->review_due_at)
                ->orWhere(fn ($q) => $q->where('review_due_at', $after->review_due_at)->where('id', '>', $after->id)))->first()
            : null;

        return $following ?? $line()->first();
    }

    /** @return array{waiting: int, late: int} */
    public function counts(): array
    {
        return [
            'waiting' => Order::awaitingReview()->count(),
            'late' => Order::awaitingReview()->where('review_due_at', '<', now())->count(),
        ];
    }

    /** Tells the reviewers once about receipts close to their deadline. Returns how many receipts. */
    public function alertReviewers(): int
    {
        $close = Order::awaitingReview()->whereNull('review_alerted_at')
            ->where('review_due_at', '<=', now()->addHours(self::ALERT_HOURS))->orderBy('review_due_at')->get()
            ->filter(function (Order $order) {
                $lead = min(self::ALERT_HOURS * 3600, (int) ($order->created_at->diffInSeconds($order->review_due_at) / 4));

                return now()->gte($order->review_due_at->copy()->subSeconds($lead));
            });
        if ($close->isEmpty()) {
            return 0;
        }
        Order::whereKey($close->modelKeys())->update(['review_alerted_at' => now()]);

        $late = $close->filter(fn (Order $order) => $order->review_due_at->isPast())->count();
        $waiting = $close->count();
        $body = match (true) {
            $late === $waiting => "وصولات تجاوزت مهلتها دون رد: {$late}.",
            $late > 0 => "وصولات تنتظر رداً قريباً: {$waiting}، منها {$late} تجاوزت مهلتها.",
            default => "وصولات تقترب نهاية مهلتها: {$waiting}. أقربها عند " . $close->first()->review_due_at->copy()->timezone('Africa/Algiers')->format('H:i') . '.',
        };

        User::whereIn('role', [Role::ADMIN, Role::STAFF])->get()
            ->filter(fn (User $user) => ! $user->isSuspended() && $user->hasAdminPermission('receipts.approve'))
            ->each(fn (User $user) => AppNotification::create([
                'user_id' => $user->id,
                'type' => 'receipts_due',
                'title' => 'وصولات دفع تنتظر مراجعتك ⏱️',
                'body' => "{$body} افتح لوحة التحكم، وصولات الدفع.",
                'data' => ['count' => $waiting],
            ]));

        return $waiting;
    }
}
