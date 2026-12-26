<?php

namespace App\Services\Admin;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\CacheManagerService;
use Illuminate\Database\Eloquent\Collection;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * BaridiMob receipt review: one implementation for the web panel, the API and the control center.
 * Approving activates the subscription (cohort membership + session quota, or course enrollment)
 * and credits the teacher's earnings exactly once, even if two staff members click together.
 */
class ReceiptReviewService
{
    public const SUBSCRIPTION_DAYS = 30;

    public function __construct(
        private readonly AuditLogger $audit,
        private readonly PlatformSettings $settings,
    ) {}

    /**
     * @param  string|null  $duplicateReason  why a receipt already approved for another order is accepted again
     * @return array{status: 'approved'|'already', order: Order}
     */
    public function approve(Order $order, User $actor, ?string $duplicateReason = null): array
    {
        $duplicateReason = trim((string) $duplicateReason);
        $result = DB::transaction(function () use ($order, $duplicateReason) {
            $locked = $this->lockWithDuplicates($order);
            if ($locked->status === Order::STATUS_COMPLETED) {
                return ['already', null];
            }
            if ($locked->status !== Order::STATUS_PENDING) {
                throw new AdminActionException('هذا الوصل رُفض أو أُرجع ماله، ولا يمكن قبوله. يرسل التلميذ وصلاً جديداً.');
            }
            $used = $this->approvedDuplicateOf($locked);
            if ($used && mb_strlen($duplicateReason) < 5) {
                throw new AdminActionException("هذا الوصل قُبل من قبل في الطلب {$used->order_number} ({$used->user?->name}). إن كانت دفعة واحدة تغطي الطلبين، اقبله من صفحة الوصولات في لوحة التحكم مع كتابة السبب.");
            }

            if ($locked->cohort_id) {
                [$teacherId, $endsAt, $sessionsLeft] = $this->activateCohort($locked);
            } elseif ($locked->course_id) {
                [$teacherId, $endsAt] = $this->activateCourse($locked);
                $sessionsLeft = null;
            } else {
                throw new AdminActionException('الفوج المرتبط بهذا الوصل حُذف، فلا يمكن تفعيل الاشتراك. ارفض الوصل واكتب للتلميذ كيف يسترجع ماله.');
            }

            $locked->update([
                'status' => Order::STATUS_COMPLETED,
                'paid_at' => now(),
                'subscription_ends_at' => $endsAt,
                'rejection_reason' => null,
            ]);

            AppNotification::create([
                'user_id' => $locked->user_id,
                'type' => 'subscription_approved',
                'title' => 'تم تأكيد اشتراكك وتفعيل حصصك ✅',
                'body' => $sessionsLeft
                    ? "تمت مصادقة الإدارة على وصل الدفع للطلب {$locked->order_number}. رصيدك الآن {$sessionsLeft} حصص، والاشتراك سارٍ حتى {$endsAt->format('Y-m-d')}."
                    : "تم التحقق من وصل الدفع للطلب {$locked->order_number}. اشتراكك سارٍ ومفعل حتى {$endsAt->format('Y-m-d')}.",
                'data' => ['cohort_id' => $locked->cohort_id, 'order_id' => $locked->id],
            ]);

            return ['approved', $teacherId];
        });

        [$status, $teacherId] = $result;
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
            ['status' => Order::STATUS_PENDING],
            ['status' => Order::STATUS_COMPLETED, 'amount' => (float) $fresh->amount],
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

            $locked->update(['status' => Order::STATUS_FAILED, 'rejection_reason' => $reason]);
            if ($locked->cohort_id) {
                CohortMember::where('cohort_id', $locked->cohort_id)
                    ->where('student_id', $locked->user_id)
                    ->where('status', 'pending')
                    ->update(['status' => 'cancelled']);
            }

            AppNotification::create([
                'user_id' => $locked->user_id,
                'type' => 'subscription_rejected',
                'title' => 'تم رفض وصل الدفع ❌',
                'body' => "السبب: {$reason}. يرجى إعادة رفع وصل واضح وصحيح.",
                'data' => ['cohort_id' => $locked->cohort_id, 'order_id' => $locked->id],
            ]);
        });

        $fresh = $order->fresh(['user', 'cohort.teacher']);
        app(CacheManagerService::class)->invalidateStudent($fresh->user_id);
        $this->audit->log('receipt.rejected', $fresh, ['status' => Order::STATUS_PENDING], ['status' => Order::STATUS_FAILED], $reason, 'receipts.approve', $actor);

        return $fresh;
    }

    /** What the student paid and how it is shared: frozen when the receipt was sent. */
    public function pricingFor(Order $order): ?array
    {
        if (isset($order->pricing_snapshot['gross_amount'])) {
            return $order->pricing_snapshot;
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
     * Other orders that used the same receipt image (hash) or the same BaridiMob transaction
     * reference: the classic way one payment is submitted twice.
     *
     * @return Collection<int, Order>
     */
    public function duplicatesOf(Order $order): Collection
    {
        if (blank($order->receipt_hash) && blank($order->tx_reference)) {
            return new Collection;
        }

        return Order::query()
            ->with('user:id,name')
            ->whereKeyNot($order->id)
            ->where(function ($q) use ($order) {
                if (filled($order->receipt_hash)) {
                    $q->orWhere('receipt_hash', $order->receipt_hash);
                }
                if (filled($order->tx_reference)) {
                    $q->orWhere('tx_reference', $order->tx_reference);
                }
            })
            ->latest()
            ->limit(10)
            ->get();
    }

    /** @return array{0: int|null, 1: Carbon, 2: int} teacher id, new end date, sessions left */
    private function activateCohort(Order $order): array
    {
        $cohort = StudyCohort::whereKey($order->cohort_id)->lockForUpdate()->first()
            ?? throw new AdminActionException('الفوج المرتبط بهذا الطلب غير موجود.');
        $pricing = $this->pricingFor($order->setRelation('cohort', $cohort));

        $member = CohortMember::where('cohort_id', $cohort->id)->where('student_id', $order->user_id)->lockForUpdate()->first()
            ?? new CohortMember(['cohort_id' => $cohort->id, 'student_id' => $order->user_id]);
        $isActive = $member->exists && $member->status === 'active';
        if (! $isActive && $cohort->members()->where('status', 'active')->count() >= $cohort->max_students) {
            throw new AdminActionException('الفوج ممتلئ. يزيد الأستاذ عدد المقاعد ثم تقبل الوصل، أو ارفضه واكتب للتلميذ كيف يسترجع ماله.');
        }

        // A renewal adds to what is left: the days not used yet, and the sessions not attended yet.
        $carries = $isActive || ($member->exists && ($order->payment_metadata['is_renewal'] ?? false));
        $previousEnd = $carries && $member->ends_at?->isFuture() ? $member->ends_at : null;
        $endsAt = ($previousEnd ?? now())->copy()->addDays(self::SUBSCRIPTION_DAYS);

        $hadLive = $carries && $member->live_access;
        $previousQuota = $hadLive ? max(0, (int) $member->sessions_quota) : 0;
        $attended = $hadLive ? max(0, (int) $member->sessions_attended) : 0;
        $cycleSessions = max(1, (int) ($pricing['included_sessions_count'] ?? $cohort->included_sessions_count ?? 8));
        $newQuota = $previousQuota + ($pricing['live_access'] ? $cycleSessions : 0);

        $member->status = 'active';
        $member->package_type = $pricing['package_type'];
        $member->price_paid_dzd = $pricing['gross_amount'];
        // Access follows what was bought. Live sessions paid for earlier can still be used up.
        $member->live_access = $pricing['live_access'] || ($hadLive && $previousQuota > $attended);
        $this->renewLibrary($member, (bool) $pricing['library_access'], $carries);
        $member->sessions_quota = $newQuota;
        $member->sessions_attended = $attended;
        if ($pricing['live_access']) {
            $member->first_session_number = $previousQuota + 1;
            $member->last_session_number = $newQuota;
        }
        $member->joined_at = $member->joined_at ?? now();
        $member->ends_at = $endsAt;
        $member->save();

        $cohort->recalculateEnrolledCount();

        TeacherEarning::firstOrCreate(
            ['order_id' => $order->id],
            [
                'teacher_id' => $cohort->earningRecipientId(),
                'institution_id' => $cohort->institution_id,
                'cohort_id' => $cohort->id,
                'package_type' => $pricing['package_type'],
                'live_gross_amount' => $pricing['live_gross_amount'],
                'library_gross_amount' => $pricing['library_gross_amount'],
                'live_platform_fee' => $pricing['live_platform_fee'],
                'library_platform_fee' => $pricing['library_platform_fee'],
                'gross_amount' => $pricing['gross_amount'],
                'platform_fee' => $pricing['platform_fee'],
                'net_amount' => $pricing['teacher_net_amount'],
                'status' => TeacherEarning::STATUS_AVAILABLE,
            ]
        );

        if ($cohort->teacher_id) {
            // In an institution's cohort the money is the institution's: the teacher hears about
            // the new student, the owner about the amount.
            $amount = $cohort->belongsToInstitution() ? '' : " (+{$pricing['teacher_net_amount']} دج)";
            AppNotification::create([
                'user_id' => $cohort->teacher_id,
                'type' => 'new_enrollment',
                'title' => 'اشتراك مؤكد جديد في فوجك 🎓',
                'body' => "اعتمدت الإدارة اشتراك {$order->user?->name} في {$cohort->name}{$amount}.",
                'data' => ['cohort_id' => $cohort->id, 'order_id' => $order->id],
            ]);
        }
        $recipientId = $cohort->earningRecipientId();
        if ($cohort->belongsToInstitution() && $recipientId && $recipientId !== $cohort->teacher_id) {
            AppNotification::create([
                'user_id' => $recipientId,
                'type' => 'new_enrollment',
                'title' => 'اشتراك مؤكد جديد في أحد أفواجكم 🎓',
                'body' => "اعتمدت الإدارة اشتراك {$order->user?->name} في {$cohort->name} (+{$pricing['teacher_net_amount']} دج).",
                'data' => ['cohort_id' => $cohort->id, 'order_id' => $order->id],
            ]);
        }

        return [$cohort->teacher_id, $endsAt, $member->live_access ? max(0, $newQuota - $attended) : 0];
    }

    /** The library stays open for the time it was paid for, also when only live sessions are renewed. */
    private function renewLibrary(CohortMember $member, bool $bought, bool $carries): void
    {
        $paidUntil = $member->library_ends_at ?? $member->ends_at;
        $stillPaid = $carries && $member->library_access && ($paidUntil === null || $paidUntil->isFuture());

        if ($bought) {
            if (! $stillPaid) {
                $member->library_access_since = now();
            }
            $member->library_access = true;
            $member->library_ends_at = null;

            return;
        }

        $member->library_access = $stillPaid;
        $member->library_ends_at = $stillPaid ? $paidUntil : null;
    }

    /** @return array{0: int|null, 1: Carbon} */
    private function activateCourse(Order $order): array
    {
        $current = Enrollment::where('user_id', $order->user_id)->where('course_id', $order->course_id)
            ->whereIn('status', [Enrollment::STATUS_ACTIVE, Enrollment::STATUS_COMPLETED])
            ->lockForUpdate()->first();
        $endsAt = ($current?->ends_at?->isFuture() ? $current->ends_at : now())->copy()->addDays(self::SUBSCRIPTION_DAYS);

        Enrollment::updateOrCreate(
            ['user_id' => $order->user_id, 'course_id' => $order->course_id],
            ['status' => Enrollment::STATUS_ACTIVE, 'enrolled_at' => now(), 'ends_at' => $endsAt]
        );

        $teacherId = $order->course?->earningRecipientId();
        if ($teacherId) {
            $gross = (float) $order->amount;
            $fee = round($gross * $this->settings->float('commission.course_rate'), 2);
            TeacherEarning::firstOrCreate(
                ['order_id' => $order->id],
                [
                    'teacher_id' => $teacherId,
                    'institution_id' => $order->course?->institution_id,
                    'course_id' => $order->course_id,
                    'gross_amount' => $gross,
                    'platform_fee' => $fee,
                    'net_amount' => round($gross - $fee, 2),
                    'status' => TeacherEarning::STATUS_AVAILABLE,
                ]
            );
        }

        return [$teacherId, $endsAt];
    }
}
