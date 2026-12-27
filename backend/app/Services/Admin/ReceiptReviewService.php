<?php

namespace App\Services\Admin;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\SupportCase;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\CacheManagerService;
use App\Services\Cohorts\SubscriptionActivator;
use App\Services\Cohorts\SubscriptionAdjuster;
use App\Services\Payments\PaidProduct;
use App\Services\Payments\ReviewDelay;
use App\Services\Support\SupportCaseService;
use Illuminate\Database\Eloquent\Collection;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * BaridiMob receipt review: one implementation for the web panel, the API and the control center.
 * Approving opens exactly what was bought (a cohort offer, one extra session, or a course) and
 * credits its teacher or institution exactly once, even if two staff members click together.
 */
class ReceiptReviewService
{
    public const SUBSCRIPTION_DAYS = SubscriptionActivator::DAYS;

    /** Rules and messages: whoever accepts a receipt says how much is written on it. */
    public const RECEIVED_RULE = [
        ['received_amount' => ['required', 'numeric', 'min:0', 'max:10000000']],
        ['received_amount.*' => 'اكتب المبلغ الذي تراه في صورة الوصل. إن لم يظهر لك الحقل، اقبل الوصل من لوحة التحكم.'],
    ];

    public function __construct(
        private readonly AuditLogger $audit,
        private readonly SubscriptionActivator $subscriptions,
        private readonly ReviewDelay $delay,
    ) {}

    /**
     * @param  string|null  $duplicateReason  why a receipt already approved for another order is accepted again
     * @param  SupportCase|null  $complaint  the open complaint that shows a rejection was wrong
     * @param  float|null  $received  the amount the reviewer read on the receipt; it wins over what the student typed
     * @return array{status: 'approved'|'already', order: Order}
     */
    public function approve(Order $order, User $actor, ?string $duplicateReason = null, ?SupportCase $complaint = null, ?float $received = null): array
    {
        $duplicateReason = trim((string) $duplicateReason);
        $result = DB::transaction(function () use ($order, $actor, $duplicateReason, $complaint, $received) {
            $locked = $this->lockWithDuplicates($order);
            if ($locked->status === Order::STATUS_COMPLETED) {
                return ['already', null, null, 0];
            }
            $complaint = $complaint ? SupportCase::open()->where('order_id', $locked->id)->lockForUpdate()->find($complaint->id) : null;
            if ($locked->status !== Order::STATUS_PENDING && ! ($complaint && $locked->status === Order::STATUS_FAILED)) {
                throw new AdminActionException('هذا الوصل رُفض أو أُرجع ماله، ولا يمكن قبوله. يرسل التلميذ وصلاً جديداً، أو تقبله من شكواه إن اشتكى.');
            }
            $paid = $received ?? $locked->receivedAmount();
            if ($missing = $locked->missingFrom($paid)) {
                throw new AdminActionException("المبلغ ناقص: السعر {$this->plain((float) $locked->amount)} دج والمدفوع {$this->plain($paid)} دج، ينقص {$this->plain($missing)} دج. لا يُقبل الوصل حتى يكون المبلغ كاملاً.");
            }
            $used = $this->approvedDuplicateOf($locked);
            if ($used && mb_strlen($duplicateReason) < 5) {
                throw new AdminActionException("هذا الوصل قُبل من قبل في الطلب {$used->order_number} ({$used->user?->name}). إن كانت دفعة واحدة تغطي الطلبين، اقبله من صفحة الوصولات في لوحة التحكم مع كتابة السبب.");
            }

            $lostDays = $this->delay->days($locked, $complaint);
            if ($locked->package_type === Order::PRODUCT_EXTRA_SESSION) {
                [$teacherId, $endsAt, $opened] = $this->openExtraSession($locked);
            } elseif ($locked->cohort_id) {
                [$teacherId, $endsAt, $opened] = $this->activateCohort($locked, $lostDays);
            } elseif ($locked->course_id) {
                [$teacherId, $endsAt, $opened] = $this->activateCourse($locked, $lostDays);
            } else {
                throw new AdminActionException('الفوج المرتبط بهذا الوصل حُذف، فلا يمكن تفعيل الاشتراك. ارفض الوصل واكتب للتلميذ كيف يسترجع ماله.');
            }

            $before = $locked->status;
            if ($lostDays > 0) {
                $opened .= " أضفنا لاشتراكك أياماً عن تأخرنا في الرد: {$lostDays}.";
            }
            $locked->update([
                'status' => Order::STATUS_COMPLETED,
                'paid_at' => now(),
                'decided_at' => now(),
                'verified_amount' => $received ?? $locked->verified_amount,
                'credited_days' => $lostDays,
                'subscription_ends_at' => $endsAt,
                'rejection_reason' => null,
            ]);
            app(SupportCaseService::class)->closeWithApproval($locked, $actor, $lostDays);

            AppNotification::create([
                'user_id' => $locked->user_id,
                'type' => 'subscription_approved',
                'title' => 'تم قبول وصل الدفع ✅',
                'body' => "قبلت الإدارة وصلك للطلب {$locked->order_number}: {$locked->productLabel()}، «{$locked->productTitle()}». {$opened}",
                'data' => ['cohort_id' => $locked->cohort_id, 'course_id' => $locked->course_id, 'order_id' => $locked->id],
            ]);

            return ['approved', $teacherId, $before, $lostDays];
        });

        [$status, $teacherId, $before, $lostDays] = $result;
        $fresh = $order->fresh(['user', 'cohort.teacher']);
        if ($status === 'already') {
            return ['status' => 'already', 'order' => $fresh];
        }

        $cache = app(CacheManagerService::class);
        $cache->invalidateStudent($fresh->user_id);
        if ($teacherId) {
            $cache->invalidateTeacher($teacherId);
        }

        $this->audit->log(
            'receipt.approved',
            $fresh,
            ['status' => $before],
            ['status' => Order::STATUS_COMPLETED, 'amount' => (float) $fresh->amount, 'received' => $fresh->receivedAmount()] + ($lostDays > 0 ? ['credited_days' => $lostDays] : []),
            $duplicateReason !== '' ? $duplicateReason : null,
            'receipts.approve',
            $actor,
        );

        return ['status' => 'approved', 'order' => $fresh];
    }

    public function reject(Order $order, string $reason, User $actor): Order
    {
        $reason = TeacherReviewService::requireReason($reason);

        DB::transaction(function () use ($order, $reason) {
            $locked = Order::whereKey($order->id)->lockForUpdate()->first();
            if (! $locked) {
                throw new AdminActionException('الطلب غير موجود.', 404);
            }
            if ($locked->status === Order::STATUS_COMPLETED) {
                throw new AdminActionException('لا يمكن رفض وصل تم قبوله مسبقاً.');
            }
            if ($locked->status !== Order::STATUS_PENDING) {
                throw new AdminActionException('تمت معالجة هذا الوصل مسبقاً.');
            }

            $locked->update(['status' => Order::STATUS_FAILED, 'rejection_reason' => $reason, 'decided_at' => now()]);
            if ($locked->cohort_id && $locked->package_type !== Order::PRODUCT_EXTRA_SESSION) {
                CohortMember::where('cohort_id', $locked->cohort_id)
                    ->where('student_id', $locked->user_id)
                    ->where('status', 'pending')
                    ->update(['status' => 'cancelled']);
            }

            AppNotification::create([
                'user_id' => $locked->user_id,
                'type' => 'subscription_rejected',
                'title' => 'تم رفض وصل الدفع ❌',
                'body' => "السبب: {$reason}. أرسل وصلاً صحيحاً، أو اضغط «لدي مشكلة» بجانب الدفع في اشتراكاتك إن كان الرفض خطأ.",
                'data' => ['cohort_id' => $locked->cohort_id, 'order_id' => $locked->id],
            ]);
        });

        $fresh = $order->fresh(['user', 'cohort.teacher']);
        app(CacheManagerService::class)->invalidateStudent($fresh->user_id);
        $this->audit->log('receipt.rejected', $fresh, ['status' => Order::STATUS_PENDING], ['status' => Order::STATUS_FAILED], $reason, 'receipts.approve', $actor);

        return $fresh;
    }

    private function plain(float $amount): string
    {
        return rtrim(rtrim(number_format($amount, 2, '.', ''), '0'), '.');
    }

    /** What the student paid and how it is shared: frozen when the receipt was sent. */
    public function pricingFor(Order $order): ?array
    {
        if (isset($order->pricing_snapshot['gross_amount'])) {
            return $order->pricing_snapshot;
        }

        // Receipts from before the price was frozen on the order.
        if ($order->course_id && $order->course) {
            return PaidProduct::course($order->course, (float) $order->amount)->pricing;
        }

        return $order->cohort?->pricingForAmount($order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE, (float) $order->amount);
    }

    /** An already approved order paid with this same receipt, if any. */
    public function approvedDuplicateOf(Order $order): ?Order
    {
        // Very short references ("123") are typing noise, not proof of the same transfer.
        $reference = mb_strlen((string) $order->tx_reference) >= 6 ? $order->tx_reference : null;
        if (blank($order->receipt_hash) && $reference === null) {
            return null;
        }

        return Order::with('user:id,name')
            ->whereKeyNot($order->id)
            ->where('status', Order::STATUS_COMPLETED)
            ->where(fn ($q) => $q
                ->when(filled($order->receipt_hash), fn ($q) => $q->orWhere('receipt_hash', $order->receipt_hash))
                ->when($reference !== null, fn ($q) => $q->orWhere('tx_reference', $reference)))
            ->first();
    }

    /**
     * Locks the order together with every order that shows the same receipt, always in the same
     * sequence, so that two staff members cannot approve one payment twice at the same moment.
     */
    private function lockWithDuplicates(Order $order): Order
    {
        $order = Order::find($order->id) ?? throw new AdminActionException('الطلب غير موجود.', 404);

        return Order::whereKey($order->id)
            ->when(filled($order->receipt_hash), fn ($q) => $q->orWhere('receipt_hash', $order->receipt_hash))
            ->when(filled($order->tx_reference), fn ($q) => $q->orWhere('tx_reference', $order->tx_reference))
            ->orderBy('id')
            ->lockForUpdate()
            ->get()
            ->find($order->id) ?? throw new AdminActionException('الطلب غير موجود.', 404);
    }

    /**
     * Other orders that show the same receipt image (hash), the same transaction number, or the
     * same sender, amount and day: the classic ways one payment is submitted twice.
     *
     * @return Collection<int, Order>
     */
    public function duplicatesOf(Order $order): Collection
    {
        $sameTransfer = $order->sender_account !== null && $order->paid_amount !== null && $order->transfer_date !== null;
        if (blank($order->receipt_hash) && blank($order->tx_reference) && ! $sameTransfer) {
            return new Collection;
        }

        return Order::query()
            ->with('user:id,name')
            ->whereKeyNot($order->id)
            ->where(function ($q) use ($order, $sameTransfer) {
                if (filled($order->receipt_hash)) {
                    $q->orWhere('receipt_hash', $order->receipt_hash);
                }
                if (filled($order->tx_reference)) {
                    $q->orWhere('tx_reference', $order->tx_reference);
                }
                if ($sameTransfer) {
                    // Two different transaction numbers prove two different transfers.
                    $q->orWhere(fn ($q) => $q
                        ->where('sender_account', $order->sender_account)
                        ->where('paid_amount', $order->paid_amount)
                        ->whereDate('transfer_date', $order->transfer_date)
                        ->when(filled($order->tx_reference), fn ($q) => $q->whereNull('tx_reference')));
                }
            })
            ->latest()
            ->limit(10)
            ->get();
    }

    /** Why another order is in duplicatesOf(). */
    public function matchLabel(Order $order, Order $other): string
    {
        return match (true) {
            filled($order->receipt_hash) && $order->receipt_hash === $other->receipt_hash => 'نفس صورة الوصل',
            filled($order->tx_reference) && $order->tx_reference === $other->tx_reference => 'نفس رقم العملية',
            default => 'نفس المرسل والمبلغ والتاريخ',
        };
    }

    /** @return array{0: int|null, 1: Carbon, 2: string} teacher id, end date, what the student has now */
    private function activateCohort(Order $order, int $lostDays): array
    {
        $cohort = $this->lockedCohort($order);
        $pricing = $this->pricingFor($order);
        $member = $this->subscriptions->activate($cohort, $order->user_id, $pricing, (bool) ($order->payment_metadata['is_renewal'] ?? false));

        if ($lostDays > 0) {
            app(SubscriptionAdjuster::class)->extend($order, $lostDays);
            $member->refresh();
        }

        $this->credit($order, $pricing, $cohort);
        $this->announceSale($order, $pricing, $cohort, "اشتراك {$order->user?->name} في {$cohort->name} ({$order->productLabel()})");

        $until = "الاشتراك سارٍ حتى {$member->ends_at->format('Y-m-d')}.";

        return [$cohort->teacher_id, $member->ends_at, $member->live_access ? "رصيدك الآن {$member->remainingSessions()} حصص. {$until}" : $until];
    }

    /** One extra session: opens that class only, the subscription does not change. */
    private function openExtraSession(Order $order): array
    {
        $session = $order->classroomSession;
        if (! $session || $session->isEnded() || $session->status === ClassroomSession::STATUS_CANCELLED || $session->isExpired()) {
            throw new AdminActionException('هذه الحصة الإضافية انتهت أو أُلغيت، فلا يستفيد منها التلميذ. ارفض الوصل واكتب له كيف يسترجع ماله.');
        }
        $cohort = $this->lockedCohort($order);
        $pricing = $this->pricingFor($order);

        $this->credit($order, $pricing, $cohort);
        $this->announceSale($order, $pricing, $cohort, "دفع {$order->user?->name} للحصة الإضافية «{$session->title}» في {$cohort->name}");

        $when = $session->scheduled_at?->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i');

        return [$cohort->teacher_id, $session->scheduled_at?->copy()->addDay() ?? now()->addDay(), $when ? "ادخل الحصة في موعدها: {$when}." : 'يمكنك دخول الحصة.'];
    }

    /** @return array{0: int|null, 1: Carbon, 2: string} */
    private function activateCourse(Order $order, int $lostDays): array
    {
        $current = Enrollment::where('user_id', $order->user_id)->where('course_id', $order->course_id)
            ->whereIn('status', [Enrollment::STATUS_ACTIVE, Enrollment::STATUS_COMPLETED])
            ->lockForUpdate()->first();
        $endsAt = ($current?->ends_at?->isFuture() ? $current->ends_at : now())->copy()->addDays(self::SUBSCRIPTION_DAYS + $lostDays);

        Enrollment::updateOrCreate(
            ['user_id' => $order->user_id, 'course_id' => $order->course_id],
            ['status' => Enrollment::STATUS_ACTIVE, 'enrolled_at' => now(), 'ends_at' => $endsAt]
        );

        $pricing = $this->pricingFor($order);
        $this->credit($order, $pricing, $order->course);
        $this->announceSale($order, $pricing, $order->course, "اشتراك {$order->user?->name} في الدورة «{$order->course?->title}»");

        return [$order->course?->teacher_id, $endsAt, "الدورة مفتوحة لك حتى {$endsAt->format('Y-m-d')}."];
    }

    private function lockedCohort(Order $order): StudyCohort
    {
        $cohort = StudyCohort::whereKey($order->cohort_id)->lockForUpdate()->first()
            ?? throw new AdminActionException('الفوج المرتبط بهذا الطلب غير موجود.');
        $order->setRelation('cohort', $cohort);

        return $cohort;
    }

    /** The money goes to whoever it was due to when the receipt was sent, exactly once per order. */
    private function credit(Order $order, array $pricing, StudyCohort|Course|null $source): void
    {
        $recipientId = $pricing['recipient_id'] ?? $source?->earningRecipientId();
        if (! $recipientId) {
            return;
        }

        TeacherEarning::firstOrCreate(['order_id' => $order->id], [
            'teacher_id' => $recipientId,
            'institution_id' => array_key_exists('institution_id', $pricing) ? $pricing['institution_id'] : $source?->institution_id,
            'cohort_id' => $order->cohort_id,
            'course_id' => $order->course_id,
            'package_type' => $pricing['package_type'],
            'live_gross_amount' => $pricing['live_gross_amount'],
            'library_gross_amount' => $pricing['library_gross_amount'],
            'live_platform_fee' => $pricing['live_platform_fee'],
            'library_platform_fee' => $pricing['library_platform_fee'],
            'gross_amount' => $pricing['gross_amount'],
            'platform_fee' => $pricing['platform_fee'],
            'net_amount' => $pricing['teacher_net_amount'],
            'status' => TeacherEarning::STATUS_AVAILABLE,
        ]);
    }

    /** In an institution the money is the institution's: its teacher hears about the student only. */
    private function announceSale(Order $order, array $pricing, StudyCohort|Course|null $source, string $what): void
    {
        $recipientId = $pricing['recipient_id'] ?? $source?->earningRecipientId();
        foreach (array_unique(array_filter([$source?->teacher_id, $recipientId])) as $userId) {
            $amount = $userId === $recipientId ? " (+{$pricing['teacher_net_amount']} دج)" : '';
            AppNotification::create([
                'user_id' => $userId,
                'type' => 'new_enrollment',
                'title' => $source?->institution_id !== null && $userId === $recipientId ? 'دفعة مؤكدة جديدة لمؤسستكم 🎓' : 'دفعة مؤكدة جديدة 🎓',
                'body' => "اعتمدت الإدارة {$what}{$amount}.",
                'data' => ['cohort_id' => $order->cohort_id, 'course_id' => $order->course_id, 'order_id' => $order->id],
            ]);
        }
    }
}
