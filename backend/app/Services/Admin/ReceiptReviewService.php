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
use Illuminate\Support\Facades\DB;

/**
 * BaridiMob receipt review: one implementation for the web panel, the API and the control center.
 * Approving activates the subscription (cohort membership + session quota, or course enrollment)
 * and credits the teacher's earnings exactly once, even if two staff members click together.
 */
class ReceiptReviewService
{
    public function __construct(
        private readonly AuditLogger $audit,
        private readonly PlatformSettings $settings,
    ) {}

    /** @return array{status: 'approved'|'already', order: Order} */
    public function approve(Order $order, User $actor): array
    {
        $result = DB::transaction(function () use ($order) {
            $locked = Order::whereKey($order->id)->lockForUpdate()->first();
            if (! $locked) {
                throw new AdminActionException('الطلب غير موجود.', 404);
            }
            if ($locked->status === Order::STATUS_COMPLETED) {
                return ['already', null, null];
            }
            if ($locked->cohort_id && ! StudyCohort::whereKey($locked->cohort_id)->exists()) {
                throw new AdminActionException('الفوج المرتبط بهذا الطلب غير موجود.');
            }

            $endsAt = now()->addDays(30);
            $locked->update([
                'status' => Order::STATUS_COMPLETED,
                'paid_at' => now(),
                'subscription_ends_at' => $endsAt,
                'rejection_reason' => null,
            ]);

            $teacherId = null;
            $quota = null;
            if ($locked->cohort_id) {
                [$teacherId, $quota] = $this->activateCohort($locked, $endsAt);
            } elseif ($locked->course_id) {
                $teacherId = $this->activateCourse($locked, $endsAt);
            }

            AppNotification::create([
                'user_id' => $locked->user_id,
                'type' => 'subscription_approved',
                'title' => 'تم تأكيد اشتراكك وتفعيل حصصك ✅',
                'body' => $quota !== null
                    ? "تمت مصادقة الإدارة على وصل الدفع للطلب {$locked->order_number}. رصيدك الآن {$quota} حصص، والاشتراك سارٍ حتى {$endsAt->format('Y-m-d')}."
                    : "تم التحقق من وصل الدفع للطلب {$locked->order_number}. اشتراكك سارٍ ومفعل حتى {$endsAt->format('Y-m-d')}.",
                'data' => ['cohort_id' => $locked->cohort_id, 'order_id' => $locked->id],
            ]);

            return ['approved', $teacherId, $locked];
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
            permission: 'receipts.approve',
            actor: $actor,
        );

        return ['status' => 'approved', 'order' => $fresh];
    }

    public function reject(Order $order, string $reason, User $actor): Order
    {
        $reason = TeacherReviewService::requireReason($reason);
        if ($order->status === Order::STATUS_COMPLETED) {
            throw new AdminActionException('لا يمكن رفض وصل تم قبوله مسبقاً.');
        }
        $before = ['status' => $order->status];

        $order->update(['status' => Order::STATUS_FAILED, 'rejection_reason' => $reason]);

        if ($order->cohort_id) {
            CohortMember::where('cohort_id', $order->cohort_id)
                ->where('student_id', $order->user_id)
                ->where('status', 'pending')
                ->update(['status' => 'rejected']);
        }

        AppNotification::create([
            'user_id' => $order->user_id,
            'type' => 'subscription_rejected',
            'title' => 'تم رفض وصل الدفع ❌',
            'body' => "السبب: {$reason}. يرجى إعادة رفع وصل واضح وصحيح.",
            'data' => ['cohort_id' => $order->cohort_id, 'order_id' => $order->id],
        ]);

        app(CacheManagerService::class)->invalidateStudent($order->user_id);
        $this->audit->log('receipt.rejected', $order, $before, ['status' => Order::STATUS_FAILED], $reason, 'receipts.approve', $actor);

        return $order->fresh(['user', 'cohort.teacher']);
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

    /** @return array{0: int|null, 1: int} teacher id, new session quota */
    private function activateCohort(Order $order, \DateTimeInterface $endsAt): array
    {
        $cohort = StudyCohort::findOrFail($order->cohort_id);
        $pricing = $cohort->resolvePackagePricing($order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE);
        $cycleSessions = max(1, (int) ($cohort->included_sessions_count ?? 8));

        $member = CohortMember::firstOrNew(['cohort_id' => $cohort->id, 'student_id' => $order->user_id]);
        $isRenewal = (bool) ($order->payment_metadata['is_renewal'] ?? false)
            || ($member->exists && $member->status === 'active');
        $previousQuota = $isRenewal ? max(0, (int) ($member->sessions_quota ?? 0)) : 0;
        $newQuota = $previousQuota + $cycleSessions;

        $member->status = 'active';
        $member->package_type = $pricing['package_type'];
        $member->price_paid_dzd = $pricing['gross_amount'];
        $member->live_access = $isRenewal ? ((bool) $member->live_access || $pricing['live_access']) : $pricing['live_access'];
        $member->library_access = $isRenewal ? ((bool) $member->library_access || $pricing['library_access']) : $pricing['library_access'];
        $member->sessions_quota = $newQuota;
        $member->sessions_attended = $isRenewal ? ($member->sessions_attended ?? 0) : 0;
        $member->first_session_number = $previousQuota + 1;
        $member->last_session_number = $newQuota;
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

        return [$cohort->teacher_id, $newQuota];
    }

    private function activateCourse(Order $order, \DateTimeInterface $endsAt): ?int
    {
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

        return $teacherId;
    }
}
