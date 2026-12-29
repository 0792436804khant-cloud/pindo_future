<?php

namespace App\Services\Support;

use App\Models\CaseMessage;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\SupportCase;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Admin\TeacherReviewService;
use App\Services\CacheManagerService;
use App\Services\Cohorts\SubscriptionAdjuster;
use App\Services\Payments\EarningLedger;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Complaints about a receipt and questions to the support team: opened by the user, answered in a
 * conversation, and closed only by a decision. Each decision does what it says (approves the
 * receipt, records the refund, adds the days) in the same transaction as the closing.
 */
class SupportCaseService
{
    /** A complaint about a receipt can be opened this long after we answered the receipt. */
    public const WINDOW_DAYS = 60;

    private const MAX_OPEN_QUESTIONS = 5;

    private const MAX_CASES_PER_ORDER = 5;

    public function __construct(
        private readonly CaseConversation $conversation,
        private readonly ReceiptReviewService $receipts,
        private readonly SubscriptionAdjuster $subscriptions,
        private readonly EarningLedger $earnings,
        private readonly CacheManagerService $cache,
        private readonly AuditLogger $audit,
    ) {}

    /** @return array<string, string> what the student can complain about now; empty when nothing is due */
    public function reasonsFor(Order $order): array
    {
        $since = $order->decided_at ?? $order->created_at;
        if ($order->status !== Order::STATUS_PENDING && $since?->lt(now()->subDays(self::WINDOW_DAYS))) {
            return [];
        }
        $reasons = match ($order->status) {
            Order::STATUS_PENDING => $order->isLate() ? ['late_review', 'refund', 'receipt_other'] : [],
            Order::STATUS_FAILED => ['rejected_wrongly', 'refund', 'receipt_other'],
            Order::STATUS_COMPLETED => ['not_activated', 'refund', 'receipt_other'],
            default => ['receipt_other'],
        };

        return array_intersect_key(SupportCase::RECEIPT_REASONS, array_flip($reasons));
    }

    public function complain(Order $order, User $user, string $reason, string $message, ?UploadedFile $image = null): SupportCase
    {
        return DB::transaction(function () use ($order, $user, $reason, $message, $image) {
            $order = Order::whereKey($order->id)->lockForUpdate()->firstOrFail();
            if ($order->supportCases()->open()->exists()) {
                throw new AdminActionException('لديك شكوى مفتوحة على هذا الوصل. تابعها في محادثتها.');
            }
            if ($order->status === Order::STATUS_PENDING && ! $order->isLate()) {
                $until = $order->review_due_at?->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i');
                throw new AdminActionException('وصلك قيد المراجعة' . ($until ? "، ونرد عليك قبل {$until}" : '') . '. إن لم يصلك الرد في وقته، يمكنك فتح شكوى.');
            }
            if (! array_key_exists($reason, $this->reasonsFor($order)) || $order->supportCases()->count() >= self::MAX_CASES_PER_ORDER) {
                throw new AdminActionException('لا يمكن فتح هذه الشكوى على هذا الوصل. راسل الدعم من حسابك.');
            }

            $case = $this->open($user, $reason, $message, $image, $order);
            $this->earnings->hold($order);

            return $case;
        });
    }

    public function ask(User $user, string $category, string $message, ?UploadedFile $image = null): SupportCase
    {
        return DB::transaction(function () use ($user, $category, $message, $image) {
            User::whereKey($user->id)->lockForUpdate()->first();
            if (SupportCase::open()->where('user_id', $user->id)->whereNull('order_id')->where('category', '!=', SupportCase::FROM_ADMIN)->count() >= self::MAX_OPEN_QUESTIONS) {
                throw new AdminActionException('لديك عدة طلبات مفتوحة. تابعها في «رسائلي مع الإدارة» قبل فتح طلب جديد.');
            }

            return $this->open($user, $category, $message, $image);
        });
    }

    /** The user writes again; the staff hears about it once, not for every line. */
    public function reply(SupportCase $case, User $user, ?string $message, ?UploadedFile $image = null): CaseMessage
    {
        return DB::transaction(function () use ($case, $user, $message, $image) {
            $case = $this->locked($case);
            $sent = $this->conversation->add($case, $user, false, $message, $image);
            if ($case->waiting_on !== SupportCase::WAITING_STAFF) {
                $case->update(['waiting_on' => SupportCase::WAITING_STAFF, 'waiting_since' => now()]);
                $this->tellStaff($case, 'رد جديد في محادثة', $message);
            }

            return $sent;
        });
    }

    public function answer(SupportCase $case, User $actor, ?string $message, ?UploadedFile $image = null): CaseMessage
    {
        return DB::transaction(function () use ($case, $actor, $message, $image) {
            $case = $this->locked($case);
            $sent = $this->conversation->add($case, $actor, true, $message, $image);
            $case->update(['waiting_on' => SupportCase::WAITING_USER, 'waiting_since' => now()]);
            $this->conversation->tellUser($case, 'ردّت عليك الإدارة 💬', $sent->body ?? 'أرسلت لك الإدارة صورة.');

            return $sent;
        });
    }

    /** The administration writes to a user first. They read it in the app and can answer there. */
    public function message(User $to, User $actor, ?string $message, ?UploadedFile $image = null): SupportCase
    {
        if (! $actor->hasAdminPermission('notifications.send')) {
            throw new AdminActionException('ليست لك صلاحية إرسال الرسائل.', 403);
        }
        app(TeacherReviewService::class)->guardScope($actor, $to);
        if ($to->isSuspended()) {
            throw new AdminActionException("حساب {$to->name} مجمّد، ولن تصله الرسالة.");
        }

        return DB::transaction(function () use ($to, $actor, $message, $image) {
            User::whereKey($to->id)->lockForUpdate()->first();
            $case = SupportCase::open()->where('user_id', $to->id)->where('category', SupportCase::FROM_ADMIN)->first()
                ?? SupportCase::create(['user_id' => $to->id, 'category' => SupportCase::FROM_ADMIN]);
            $sent = $this->conversation->add($case, $actor, true, $message, $image);
            $case->update(['waiting_on' => SupportCase::WAITING_USER, 'waiting_since' => now()]);
            $this->conversation->tellUser($case, 'رسالة من الإدارة 💬', $sent->body ?? 'أرسلت لك الإدارة صورة.');
            $this->audit->log('user.messaged', $to, after: ['case_id' => $case->id, 'message' => Str::limit((string) $message, 300)], permission: 'notifications.send', actor: $actor);

            return $case;
        });
    }

    public function withdraw(SupportCase $case): SupportCase
    {
        return DB::transaction(function () use ($case) {
            $case = $this->locked($case);

            return $this->close($case, SupportCase::DECISION_WITHDRAWN);
        });
    }

    /** The receipt was good after all, or its review is late: approve it now. */
    public function approveReceipt(SupportCase $case, User $actor, ?float $received = null, ?string $duplicateReason = null): SupportCase
    {
        $this->receipts->approve($this->orderOf($case), $actor, $duplicateReason, $case, $received);

        return $case->refresh();
    }

    /** Called when a receipt is approved, from its own page or from the complaint. */
    public function closeWithApproval(Order $order, User $actor, int $creditedDays): void
    {
        $order->supportCases()->open()->lockForUpdate()->get()
            ->each(fn (SupportCase $case) => $this->close($case, SupportCase::DECISION_APPROVED, $actor, extra: ['added_days' => $creditedDays]));
    }

    /**
     * Records money the owner already sent back. What the student overpaid costs the teacher
     * nothing; the rest is taken back from the teacher and the platform in proportion.
     *
     * @param  bool  $closeAccess  also ends what the receipt opened (always, if it opened nothing yet)
     */
    public function refund(SupportCase $case, User $actor, float $amount, string $reference, bool $closeAccess, string $note): SupportCase
    {
        $note = TeacherReviewService::requireReason($note);
        $reference = trim($reference);
        if ($reference === '') {
            throw new AdminActionException('اكتب رقم عملية التحويل الذي أرجعت به المال.');
        }

        return DB::transaction(function () use ($case, $actor, $amount, $reference, $closeAccess, $note) {
            $order = Order::whereKey($this->orderOf($case)->id)->lockForUpdate()->firstOrFail();
            $case = $this->locked($case);
            if ($order->status === Order::STATUS_REFUNDED) {
                throw new AdminActionException('أُرجع مال هذا الوصل من قبل.');
            }
            $left = $this->refundable($order);
            if ($amount < 1 || $amount > $left) {
                throw new AdminActionException("المبلغ يجب أن يكون بين 1 و{$left} دج.");
            }

            $before = ['status' => $order->status, 'refunded_amount' => (float) $order->refunded_amount];
            $approved = $order->status === Order::STATUS_COMPLETED;
            $closeAccess = $closeAccess || ! $approved;
            $deducted = 0.0;
            if ($approved) {
                $price = (float) $order->amount;
                $overpaid = max(0, (float) $order->receivedAmount() - $price - (float) $order->refunded_amount);
                $shared = max(0, $amount - $overpaid);
                $deducted = $price > 0 ? $this->earnings->reverse($order, $shared / $price) : 0.0;
            }
            $order->update([
                'status' => $closeAccess ? Order::STATUS_REFUNDED : $order->status,
                'refunded_amount' => (float) $order->refunded_amount + $amount,
                'decided_at' => $order->decided_at ?? now(),
            ]);
            if ($approved && $closeAccess) {
                $this->subscriptions->takeBack($order);
            } elseif ($order->cohort_id) {
                CohortMember::where('cohort_id', $order->cohort_id)->where('student_id', $order->user_id)
                    ->where('status', 'pending')->update(['status' => 'cancelled']);
            }

            $case = $this->close($case, SupportCase::DECISION_REFUNDED, $actor, $note, ['refund_amount' => $amount, 'refund_reference' => $reference]);
            $this->conversation->tellUser($case, 'أُرجع مالك 💸',
                "أرجعنا لك {$amount} دج عن الطلب {$order->order_number} (العملية {$reference}). {$note}"
                . ($approved && $closeAccess ? ' أُغلق ما فتحه هذا الدفع.' : ''));
            $this->audit->log('receipt.refunded', $order, $before, ['status' => $order->status, 'refunded_amount' => (float) $order->refunded_amount, 'reference' => $reference, 'taken_from_teacher' => $deducted], $note, 'payouts.approve', $actor);

            return $case;
        });
    }

    /** How much of what the student paid was not given back yet. */
    public function refundable(Order $order): float
    {
        return round(($order->receivedAmount() ?? (float) $order->amount) - (float) $order->refunded_amount, 2);
    }

    /** Gives back lost time on an approved receipt. */
    public function compensate(SupportCase $case, User $actor, int $days, int $sessions, string $note): SupportCase
    {
        $note = TeacherReviewService::requireReason($note);
        if ($days < 0 || $sessions < 0 || $days + $sessions === 0 || $days > 60 || $sessions > 30) {
            throw new AdminActionException('حدد أياماً (حتى 60) أو حصصاً (حتى 30) تُضاف للتلميذ.');
        }

        return DB::transaction(function () use ($case, $actor, $days, $sessions, $note) {
            $order = Order::whereKey($this->orderOf($case)->id)->lockForUpdate()->firstOrFail();
            $case = $this->locked($case);
            if ($order->status !== Order::STATUS_COMPLETED) {
                throw new AdminActionException('التعويض لوصل مقبول. اقبل الوصل أولاً: يُضاف وقت التأخير وحده.');
            }
            $endsAt = $this->subscriptions->extend($order, $days, $sessions);
            $order->update([
                'credited_days' => $order->credited_days + $days,
                'subscription_ends_at' => $order->subscription_ends_at?->copy()->addDays($days),
            ]);

            $case = $this->close($case, SupportCase::DECISION_COMPENSATED, $actor, $note, ['added_days' => $days, 'added_sessions' => $sessions]);
            $added = collect([$days ? "أيام: {$days}" : null, $sessions ? "حصص: {$sessions}" : null])->filter()->implode('، ');
            $this->conversation->tellUser($case, 'أضفنا لك تعويضاً 🎁', "أضفنا لاشتراكك ({$added}). ينتهي الآن في {$endsAt->format('Y-m-d')}. {$note}");
            $this->audit->log('receipt.compensated', $order, [], ['days' => $days, 'sessions' => $sessions, 'ends_at' => $endsAt], $note, 'receipts.approve', $actor);

            return $case;
        });
    }

    /** Closes without touching the money: solved in the conversation, or refused. The user reads the note. */
    public function finish(SupportCase $case, User $actor, bool $solved, string $note): SupportCase
    {
        $note = TeacherReviewService::requireReason($note);

        return DB::transaction(function () use ($case, $actor, $solved, $note) {
            $case = $this->close($this->locked($case), $solved ? SupportCase::DECISION_SOLVED : SupportCase::DECISION_DISMISSED, $actor, $note);
            $this->conversation->tellUser($case, $solved ? 'حُلّ طلبك ✅' : 'أجابت الإدارة على شكواك', $note);

            return $case;
        });
    }

    /** Only for cases closed without money or days, which would otherwise be counted twice. */
    public function reopen(SupportCase $case, User $actor, string $reason): SupportCase
    {
        $reason = TeacherReviewService::requireReason($reason);

        return DB::transaction(function () use ($case, $actor, $reason) {
            $order = $case->order_id ? Order::whereKey($case->order_id)->lockForUpdate()->first() : null;
            $case = SupportCase::whereKey($case->id)->lockForUpdate()->firstOrFail();
            if (! in_array($case->decision, [SupportCase::DECISION_SOLVED, SupportCase::DECISION_DISMISSED], true)) {
                throw new AdminActionException('لا يمكن إعادة فتح هذا الملف.');
            }
            if ($order?->supportCases()->open()->exists()) {
                throw new AdminActionException('توجد شكوى أخرى مفتوحة على نفس الوصل.');
            }
            $before = $case->only(['status', 'decision']);
            $case->update(['status' => SupportCase::STATUS_OPEN, 'decision' => null, 'decision_note' => null, 'resolved_by' => null, 'resolved_at' => null,
                'waiting_on' => SupportCase::WAITING_STAFF, 'waiting_since' => now()]);
            if ($order) {
                $this->earnings->hold($order);
            }
            $this->conversation->tellUser($case, 'أعدنا فتح ملفك', 'نراجع طلبك من جديد، ويصلك الرد هنا.');
            $this->audit->log('case.reopened', $case, $before, ['status' => $case->status], $reason, 'receipts.approve', $actor);

            return $case;
        });
    }

    private function open(User $user, string $category, string $message, ?UploadedFile $image, ?Order $order = null): SupportCase
    {
        $case = SupportCase::create(['user_id' => $user->id, 'order_id' => $order?->id, 'category' => $category, 'waiting_since' => now()]);
        $this->conversation->add($case, $user, false, $message, $image);
        $this->tellStaff($case, $order ? 'شكوى جديدة على وصل دفع' : 'طلب دعم جديد', $message);

        return $case;
    }

    private function close(SupportCase $case, string $decision, ?User $actor = null, ?string $note = null, array $extra = []): SupportCase
    {
        $case->update($extra + [
            'status' => SupportCase::STATUS_CLOSED,
            'decision' => $decision,
            'decision_note' => $note,
            'resolved_by' => $actor?->id,
            'resolved_at' => now(),
        ]);
        if ($case->order) {
            // A refund already told the teacher what was taken: "available again" would confuse.
            $this->earnings->release($case->order, tell: $decision !== SupportCase::DECISION_REFUNDED);
        }
        $this->cache->invalidateStudent($case->user_id);
        if ($actor) {
            $this->audit->log("case.{$decision}", $case, ['status' => SupportCase::STATUS_OPEN], ['status' => $case->status] + $extra, $note, 'receipts.approve', $actor);
        }

        return $case;
    }

    private function locked(SupportCase $case): SupportCase
    {
        $case = SupportCase::whereKey($case->id)->lockForUpdate()->firstOrFail();
        if (! $case->isOpen()) {
            throw new AdminActionException('أُغلق هذا الملف من قبل.');
        }

        return $case;
    }

    private function orderOf(SupportCase $case): Order
    {
        return $case->order ?? throw new AdminActionException('هذا الطلب غير مرتبط بوصل دفع.');
    }

    private function tellStaff(SupportCase $case, string $title, ?string $message): void
    {
        $about = $case->order ? "الطلب {$case->order->order_number}: " : '';
        $this->conversation->tellStaff('receipts.view', $title,
            "{$case->user?->name}، {$about}{$case->reasonLabel()}. " . Str::limit((string) $message, 150),
            ['case_id' => $case->id, 'order_id' => $case->order_id]);
    }
}
