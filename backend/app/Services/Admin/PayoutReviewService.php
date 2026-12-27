<?php

namespace App\Services\Admin;

use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Payments\EarningLedger;
use App\Services\TeacherPayoutService;
use Illuminate\Support\Facades\DB;

/**
 * Teacher payout decisions with maker-checker: above the configured threshold a payout needs two
 * different staff members (the first approval only marks it "processing").
 */
class PayoutReviewService
{
    public function __construct(
        private readonly TeacherPayoutService $payouts,
        private readonly AuditLogger $audit,
        private readonly PlatformSettings $settings,
        private readonly EarningLedger $earnings,
    ) {}

    public function needsSecondApproval(TeacherPayout $payout): bool
    {
        return (float) $payout->amount >= $this->settings->float('payouts.dual_approval_threshold');
    }

    /** @return array{status: 'completed'|'awaiting_second', payout: TeacherPayout} */
    public function approve(TeacherPayout $payout, User $actor, ?string $notes = null): array
    {
        return DB::transaction(function () use ($payout, $actor, $notes) {
            $payout = TeacherPayout::whereKey($payout->id)->lockForUpdate()->firstOrFail();
            if (! in_array($payout->status, [TeacherPayout::STATUS_REQUESTED, TeacherPayout::STATUS_PROCESSING], true)) {
                throw new AdminActionException('تمت معالجة طلب السحب هذا مسبقاً.');
            }

            if ($disputed = $this->earnings->disputedOrderIn($payout)) {
                throw new AdminActionException("في هذا الطلب ربح الوصل {$disputed->order_number}، وعليه شكوى مفتوحة. أجب على الشكوى أولاً، أو ارفض الطلب ليطلب الأستاذ الباقي.");
            }

            if ($this->needsSecondApproval($payout)) {
                if ($payout->first_approved_by === null) {
                    $payout->forceFill([
                        'status' => TeacherPayout::STATUS_PROCESSING,
                        'first_approved_by' => $actor->id,
                        'first_approved_at' => now(),
                        'admin_notes' => $notes ?: $payout->admin_notes,
                    ])->save();
                    $this->audit->log('payout.first_approval', $payout, ['status' => TeacherPayout::STATUS_REQUESTED], ['status' => TeacherPayout::STATUS_PROCESSING], $notes, 'payouts.approve', $actor);

                    return ['status' => 'awaiting_second', 'payout' => $payout->fresh(['teacher'])];
                }
                if ((int) $payout->first_approved_by === (int) $actor->id) {
                    throw new AdminActionException('هذا المبلغ يحتاج موافقة شخص ثانٍ غيرك (مبدأ الموافقة المزدوجة).', 403);
                }
            }

            $before = ['status' => $payout->status];
            $payout->forceFill(['approved_by' => $actor->id])->save();
            $done = $this->payouts->approve($payout, $notes);
            $this->audit->log('payout.approved', $done, $before, ['status' => $done->status, 'amount' => (float) $done->amount], $notes, 'payouts.approve', $actor);

            return ['status' => 'completed', 'payout' => $done];
        });
    }

    public function reject(TeacherPayout $payout, string $reason, User $actor): TeacherPayout
    {
        $reason = TeacherReviewService::requireReason($reason);

        return DB::transaction(function () use ($payout, $reason, $actor) {
            $payout = TeacherPayout::whereKey($payout->id)->lockForUpdate()->firstOrFail();
            if (! in_array($payout->status, [TeacherPayout::STATUS_REQUESTED, TeacherPayout::STATUS_PROCESSING], true)) {
                throw new AdminActionException('تمت معالجة طلب السحب هذا مسبقاً.');
            }
            $before = ['status' => $payout->status];
            $done = $this->payouts->reject($payout, $reason);
            $this->earnings->holdDisputedOf($payout->teacher_id);
            $this->audit->log('payout.rejected', $done, $before, ['status' => $done->status], $reason, 'payouts.approve', $actor);

            return $done;
        });
    }

    /** CCP / RIP shown masked except to people who approve payouts. */
    public static function maskAccount(?string $account): string
    {
        $account = (string) $account;
        $digits = preg_replace('/\s+/', '', $account);
        if (mb_strlen($digits) <= 4) {
            return $account;
        }

        return str_repeat('•', max(4, mb_strlen($digits) - 4)) . mb_substr($digits, -4);
    }
}
