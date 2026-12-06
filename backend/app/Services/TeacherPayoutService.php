<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\Role;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\TeacherPlatform;
use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class TeacherPayoutService
{
    /**
     * Save or merge teacher's CCP / Bank payout profile into teacher_platforms.settings.
     */
    public function saveTeacherPayoutAccounts(User $teacher, array $accounts): array
    {
        $platform = TeacherPlatform::firstOrCreate(
            ['user_id' => $teacher->id],
            [
                'slug' => Str::slug($teacher->name ?: 'teacher') . '-' . $teacher->id,
                'headline' => 'أستاذ معتمد على منصة Pindo Future',
                'bio' => '',
                'settings' => [],
            ]
        );

        $settings = is_array($platform->settings) ? $platform->settings : [];
        $existing = is_array($settings['payout_accounts'] ?? null) ? $settings['payout_accounts'] : [];

        $merged = [
            'ccp_account' => array_key_exists('ccp_account', $accounts)
                ? trim((string) ($accounts['ccp_account'] ?? ''))
                : ($existing['ccp_account'] ?? ''),
            'bank_name' => array_key_exists('bank_name', $accounts)
                ? trim((string) ($accounts['bank_name'] ?? ''))
                : ($existing['bank_name'] ?? ''),
            'bank_account_rib' => array_key_exists('bank_account_rib', $accounts)
                ? trim((string) ($accounts['bank_account_rib'] ?? ''))
                : ($existing['bank_account_rib'] ?? ''),
            'account_holder_name' => array_key_exists('account_holder_name', $accounts)
                ? trim((string) ($accounts['account_holder_name'] ?? ''))
                : ($existing['account_holder_name'] ?? $teacher->name),
            'preferred_method' => $accounts['preferred_method'] ?? ($existing['preferred_method'] ?? 'ccp'),
        ];

        $settings['payout_accounts'] = $merged;
        $platform->update(['settings' => $settings]);
        Cache::forget("teacher:dashboard:{$teacher->id}");

        return $merged;
    }

    /**
     * Read teacher's saved CCP / Bank payout profile cleanly.
     */
    public function getTeacherPayoutAccounts(User $teacher): array
    {
        $teacher->loadMissing('teacherPlatform');
        $settings = is_array($teacher->teacherPlatform?->settings) ? $teacher->teacherPlatform->settings : [];
        $saved = is_array($settings['payout_accounts'] ?? null) ? $settings['payout_accounts'] : [];

        return [
            'ccp_account' => (string) ($saved['ccp_account'] ?? ''),
            'bank_name' => (string) ($saved['bank_name'] ?? ''),
            'bank_account_rib' => (string) ($saved['bank_account_rib'] ?? ''),
            'account_holder_name' => (string) ($saved['account_holder_name'] ?? $teacher->name),
            'preferred_method' => (string) ($saved['preferred_method'] ?? 'ccp'),
        ];
    }

    /**
     * Submit a teacher payout request, lock available earnings, save account profile,
     * and notify all Admins + Teacher immediately.
     */
    public function submitRequest(User $teacher, array $payload): TeacherPayout
    {
        $requestedAmount = (float) $payload['amount'];
        $method = $payload['payout_method'] ?? 'ccp';
        $ccpAccount = trim((string) ($payload['ccp_account'] ?? ''));
        $bankName = trim((string) ($payload['bank_name'] ?? ''));
        $bankRib = trim((string) ($payload['bank_account_rib'] ?? ''));
        $holderName = trim((string) ($payload['account_holder_name'] ?? '')) ?: $teacher->name;

        $destinationAccount = trim((string) ($payload['destination_account'] ?? ''));
        if ($destinationAccount === '') {
            if ($method === 'bank_transfer') {
                $destinationAccount = trim("{$bankName} • {$bankRib}", ' •');
            } else {
                $destinationAccount = $ccpAccount;
            }
        }

        // Persist non-empty account fields to teacher's payout profile
        $profileUpdate = [
            'account_holder_name' => $holderName,
            'preferred_method' => in_array($method, ['ccp', 'baridimob', 'bank_transfer'], true) ? $method : 'ccp',
        ];
        if ($ccpAccount !== '') {
            $profileUpdate['ccp_account'] = $ccpAccount;
        }
        if ($bankName !== '') {
            $profileUpdate['bank_name'] = $bankName;
        }
        if ($bankRib !== '') {
            $profileUpdate['bank_account_rib'] = $bankRib;
        }
        $this->saveTeacherPayoutAccounts($teacher, $profileUpdate);

        return DB::transaction(function () use (
            $teacher,
            $requestedAmount,
            $method,
            $destinationAccount,
            $ccpAccount,
            $bankName,
            $bankRib,
            $holderName
        ) {
            // Lock the teacher's available earnings first so concurrent requests serialize,
            // then re-check the balance inside the lock (prevents double withdrawal races).
            $availableEarnings = TeacherEarning::where('teacher_id', $teacher->id)
                ->where('status', TeacherEarning::STATUS_AVAILABLE)
                ->orderBy('created_at', 'asc')
                ->orderBy('id', 'asc')
                ->lockForUpdate()
                ->get();

            $availableBalance = round((float) $availableEarnings->sum(fn (TeacherEarning $e) => (float) $e->net_amount), 2);
            if ($requestedAmount - $availableBalance > 0.001) {
                throw new \DomainException(
                    "المبلغ المطلوب ({$requestedAmount} دج) يتجاوز رصيدك المتاح للسحب ({$availableBalance} دج)."
                );
            }

            $payout = TeacherPayout::create([
                'teacher_id' => $teacher->id,
                'amount' => $requestedAmount,
                'currency' => 'DZD',
                'status' => TeacherPayout::STATUS_REQUESTED,
                'payout_method' => $method,
                'destination_account' => $destinationAccount,
                'ccp_account' => $ccpAccount !== '' ? $ccpAccount : null,
                'bank_name' => $bankName !== '' ? $bankName : null,
                'bank_account_rib' => $bankRib !== '' ? $bankRib : null,
                'account_holder_name' => $holderName,
            ]);

            // Reserve exactly the requested amount. When an earning is larger than what is still
            // needed, split it so the unrequested remainder stays available to the teacher.
            $accumulated = 0.0;
            foreach ($availableEarnings as $earning) {
                $stillNeeded = round($requestedAmount - $accumulated, 2);
                if ($stillNeeded <= 0) {
                    break;
                }

                $net = round((float) $earning->net_amount, 2);
                if ($net - $stillNeeded > 0.001) {
                    $remainder = $earning->replicate();
                    $remainder->forceFill([
                        'gross_amount' => 0,
                        'platform_fee' => 0,
                        'live_gross_amount' => 0,
                        'library_gross_amount' => 0,
                        'live_platform_fee' => 0,
                        'library_platform_fee' => 0,
                        'net_amount' => round($net - $stillNeeded, 2),
                        'status' => TeacherEarning::STATUS_AVAILABLE,
                        'payout_id' => null,
                    ])->save();

                    $earning->forceFill([
                        'net_amount' => $stillNeeded,
                        'status' => TeacherEarning::STATUS_PENDING,
                        'payout_id' => $payout->id,
                    ])->save();
                    $accumulated += $stillNeeded;

                    break;
                }

                $accumulated += $net;
                $earning->update([
                    'status' => TeacherEarning::STATUS_PENDING,
                    'payout_id' => $payout->id,
                ]);
            }

            $methodLabel = match ($method) {
                'ccp' => 'حساب CCP البريدي',
                'baridimob', 'stripe_connect' => 'بريدي موب (BaridiMob)',
                'bank_transfer' => 'حوالة بنكية (' . ($bankName ?: 'بنك') . ')',
                default => $method,
            };

            // Notify all Admins in Control Center
            $adminIds = User::where('role', Role::ADMIN)->pluck('id');
            foreach ($adminIds as $adminId) {
                AppNotification::create([
                    'user_id' => $adminId,
                    'type' => 'teacher_payout_requested',
                    'title' => '💸 طلب سحب أرباح جديد من أستاذ',
                    'body' => "طلب {$teacher->name} سحب {$requestedAmount} دج عبر {$methodLabel} — الحساب: {$destinationAccount}.",
                    'data' => [
                        'payout_id' => $payout->id,
                        'payout_reference' => $payout->payout_reference,
                        'teacher_id' => $teacher->id,
                    ],
                ]);
            }

            // Confirm to teacher
            AppNotification::create([
                'user_id' => $teacher->id,
                'type' => 'payout_submitted',
                'title' => 'تم إرسال طلب السحب إلى مركز التحكم ⏳',
                'body' => "تم تسجيل طلب سحب مبلغ {$requestedAmount} دج ({$payout->payout_reference}) عبر {$methodLabel}، وسيتم تحويله من طرف الإدارة قريباً.",
                'data' => [
                    'payout_id' => $payout->id,
                    'payout_reference' => $payout->payout_reference,
                ],
            ]);

            Cache::forget("teacher:dashboard:{$teacher->id}");

            return $payout;
        });
    }

    /**
     * Admin approves payout request, marks linked earnings as paid_out, and notifies teacher.
     */
    public function approve(TeacherPayout $payout, ?string $adminNotes = null): TeacherPayout
    {
        return DB::transaction(function () use ($payout, $adminNotes) {
            $payout->update([
                'status' => TeacherPayout::STATUS_COMPLETED,
                'processed_at' => now(),
                'admin_notes' => $adminNotes ?: $payout->admin_notes,
                'rejection_reason' => null,
            ]);

            TeacherEarning::where('payout_id', $payout->id)
                ->update(['status' => TeacherEarning::STATUS_PAID_OUT]);

            AppNotification::create([
                'user_id' => $payout->teacher_id,
                'type' => 'payout_completed',
                'title' => '✅ تم تحويل مستحقاتك المالية بنجاح',
                'body' => "تمت الموافقة وإرسال مبلغ {$payout->amount} دج ({$payout->payout_reference}) إلى حسابك: {$payout->destination_account}.",
                'data' => [
                    'payout_id' => $payout->id,
                    'payout_reference' => $payout->payout_reference,
                ],
            ]);

            Cache::forget("teacher:dashboard:{$payout->teacher_id}");

            return $payout->fresh(['teacher']);
        });
    }

    /**
     * Admin rejects payout request with reason, restores linked earnings to available, and notifies teacher.
     */
    public function reject(TeacherPayout $payout, string $reason): TeacherPayout
    {
        $cleanReason = trim($reason) !== '' ? trim($reason) : 'يرجى التحقق من رقم الحساب أو اسم البنك وإعادة المحاولة.';

        return DB::transaction(function () use ($payout, $cleanReason) {
            $payout->update([
                'status' => TeacherPayout::STATUS_REJECTED,
                'rejection_reason' => $cleanReason,
                'processed_at' => now(),
            ]);

            TeacherEarning::where('payout_id', $payout->id)
                ->where('status', TeacherEarning::STATUS_PENDING)
                ->update([
                    'status' => TeacherEarning::STATUS_AVAILABLE,
                    'payout_id' => null,
                ]);

            AppNotification::create([
                'user_id' => $payout->teacher_id,
                'type' => 'payout_rejected',
                'title' => '❌ تعذر تنفيذ طلب سحب الأرباح',
                'body' => "تم رفض طلب السحب ({$payout->payout_reference}) وإرجاع الرصيد إلى حسابك المتاح. السبب: {$cleanReason}",
                'data' => [
                    'payout_id' => $payout->id,
                    'payout_reference' => $payout->payout_reference,
                ],
            ]);

            Cache::forget("teacher:dashboard:{$payout->teacher_id}");

            return $payout->fresh(['teacher']);
        });
    }

    /**
     * Format payout record cleanly for Web & Mobile Admin Control Centers + Teacher History.
     */
    public function formatPayout(TeacherPayout $p): array
    {
        $methodLabel = match ($p->payout_method) {
            'ccp' => 'حساب CCP البريدي',
            'baridimob', 'stripe_connect' => 'بريدي موب (BaridiMob)',
            'bank_transfer' => 'حوالة بنكية',
            default => $p->payout_method ?? 'CCP',
        };

        return [
            'id' => $p->id,
            'reference' => $p->payout_reference,
            'payout_reference' => $p->payout_reference,
            'teacher_id' => $p->teacher_id,
            'teacher_name' => $p->teacher?->name ?? 'أستاذ',
            'teacher_email' => $p->teacher?->email ?? '',
            'teacher_phone' => $p->teacher?->phone ?? null,
            'amount' => (float) $p->amount,
            'currency' => $p->currency ?? 'DZD',
            'payout_method' => $p->payout_method ?? 'ccp',
            'payout_method_label' => $methodLabel,
            'destination_account' => $p->destination_account ?? '-',
            'ccp_account' => $p->ccp_account,
            'bank_name' => $p->bank_name,
            'bank_account_rib' => $p->bank_account_rib,
            'account_holder_name' => $p->account_holder_name ?? ($p->teacher?->name ?? ''),
            'rejection_reason' => $p->rejection_reason,
            'admin_notes' => $p->admin_notes,
            'status' => $p->status,
            'requested_at' => $p->created_at?->diffForHumans() ?? 'مؤخراً',
            'requested_at_human' => $p->created_at?->diffForHumans() ?? 'الآن',
            'processed_at' => $p->processed_at?->toIso8601String(),
            'created_at' => $p->created_at?->toIso8601String(),
        ];
    }
}
