<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\CacheManagerService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;

class AdminDashboardController extends Controller
{
    /**
     * Unified Admin Operations & Executive Telemetry Payload.
     */
    public function index(Request $request): JsonResponse
    {
        // 1. User & Role Counts
        $totalStudentsCount = User::where('role', 'student')->count();
        $totalTeachersCount = User::where('role', 'teacher')->count();
        $verifiedTeachersCount = User::where('role', 'teacher')
            ->where('is_verified', true)
            ->count();

        $pendingVerificationsCount = User::where('role', 'teacher')
            ->where('verification_status', 'pending')
            ->count();

        // 2. Academic & Live Classroom Telemetry
        $totalCohortsCount = StudyCohort::count();
        $activeLiveSessionsCount = ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)->count();

        // 3. Platform Financials & Revenue Distribution (DZD)
        $grossRevenue = (float) TeacherEarning::sum('gross_amount');
        $platformCommission = (float) TeacherEarning::sum('platform_fee');
        $teacherNetEarnings = (float) TeacherEarning::sum('net_amount');

        // 4. Pending Teacher Payouts
        $pendingPayoutsQuery = TeacherPayout::where('status', TeacherPayout::STATUS_REQUESTED);
        $pendingPayoutsCount = $pendingPayoutsQuery->count();
        $pendingPayoutsAmount = (float) $pendingPayoutsQuery->sum('amount');

        // 5. Pending Verification Applications
        $pendingVerifications = User::where('role', 'teacher')
            ->where('verification_status', 'pending')
            ->orderByDesc('created_at')
            ->limit(10)
            ->get(['id', 'name', 'email', 'teacher_id', 'wilaya', 'teaching_subjects', 'teaching_levels', 'created_at'])
            ->map(function ($t) {
                return [
                    'id' => $t->id,
                    'name' => $t->name,
                    'email' => $t->email,
                    'teacher_id' => $t->teacher_id ?? 'TCH_' . $t->id,
                    'wilaya' => $t->wilaya ?? 'الجزائر العاصمة',
                    'subjects' => $t->teaching_subjects ?? ['الرياضيات'],
                    'submitted_at' => $t->created_at?->diffForHumans() ?? 'مؤخراً',
                ];
            });

        // 6. Pending Teacher Payout Requests
        $pendingPayouts = TeacherPayout::where('status', TeacherPayout::STATUS_REQUESTED)
            ->with('teacher')
            ->orderByDesc('created_at')
            ->limit(10)
            ->get()
            ->map(function ($p) {
                return [
                    'id' => $p->id,
                    'reference' => $p->payout_reference,
                    'teacher_id' => $p->teacher_id,
                    'teacher_name' => $p->teacher?->name ?? 'أستاذ',
                    'amount' => (float) $p->amount,
                    'currency' => $p->currency ?? 'DZD',
                    'payout_method' => $p->payout_method ?? 'BaridiMob',
                    'destination_account' => $p->destination_account ?? '-',
                    'status' => $p->status,
                    'requested_at' => $p->created_at?->diffForHumans() ?? 'مؤخراً',
                ];
            });

        // 7. Pending Subscription Payment Receipts (BaridiMob / CCP / Edahabia)
        $pendingReceipts = Order::where('status', Order::STATUS_PENDING)
            ->whereNotNull('cohort_id')
            ->with(['user:id,name,email,student_id', 'cohort.teacher:id,name'])
            ->orderByDesc('created_at')
            ->limit(25)
            ->get()
            ->map(fn (Order $o) => $this->formatPendingReceipt($o));

        return response()->json([
            'status' => 'success',
            'data' => [
                'kpis' => [
                    'total_students_count' => $totalStudentsCount,
                    'total_teachers_count' => $totalTeachersCount,
                    'verified_teachers_count' => $verifiedTeachersCount,
                    'pending_verifications_count' => $pendingVerificationsCount,
                    'total_cohorts_count' => $totalCohortsCount,
                    'active_live_sessions_count' => $activeLiveSessionsCount,
                    'gross_revenue' => $grossRevenue,
                    'platform_commission' => $platformCommission,
                    'teacher_net_earnings' => $teacherNetEarnings,
                    'pending_payouts_count' => $pendingPayoutsCount,
                    'pending_payouts_amount' => $pendingPayoutsAmount,
                    'pending_receipts_count' => $pendingReceipts->count(),
                    'sfu_cluster_capacity' => 30000,
                    'sfu_cluster_status' => 'Operational',
                ],
                'pending_verifications' => $pendingVerifications,
                'pending_payouts' => $pendingPayouts,
                'pending_receipts' => $pendingReceipts,
            ],
        ]);
    }

    /**
     * List all teacher payout requests.
     */
    public function payouts(Request $request): JsonResponse
    {
        $status = $request->query('status');

        $payouts = TeacherPayout::when($status, fn ($q) => $q->where('status', $status))
            ->with('teacher')
            ->orderByDesc('created_at')
            ->paginate(20);

        return response()->json([
            'status' => 'success',
            'data' => $payouts,
        ]);
    }

    /**
     * Approve and mark payout as completed.
     */
    public function approvePayout(int $id, Request $request): JsonResponse
    {
        $payout = TeacherPayout::findOrFail($id);

        $payout->update([
            'status' => TeacherPayout::STATUS_COMPLETED,
            'processed_at' => now(),
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'تم تأكيد تحويل المستحقات وإتمام عملية السحب بنجاح',
            'data' => $payout,
        ]);
    }

    /**
     * Reject a teacher payout request.
     */
    public function rejectPayout(int $id, Request $request): JsonResponse
    {
        $payout = TeacherPayout::findOrFail($id);

        $payout->update([
            'status' => TeacherPayout::STATUS_REJECTED,
            'processed_at' => now(),
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض طلب السحب',
            'data' => $payout,
        ]);
    }

    /**
     * List student payment receipts awaiting central Admin verification.
     */
    public function receipts(Request $request): JsonResponse
    {
        $status = $request->query('status', Order::STATUS_PENDING);

        $orders = Order::whereNotNull('cohort_id')
            ->when($status !== 'all', fn ($q) => $q->where('status', $status))
            ->with(['user:id,name,email,student_id', 'cohort.teacher:id,name'])
            ->orderByDesc('created_at')
            ->limit(50)
            ->get()
            ->map(fn (Order $o) => $this->formatPendingReceipt($o));

        return response()->json([
            'status' => 'success',
            'data' => $orders,
        ]);
    }

    /**
     * Admin approves a student's payment receipt, activates cohort access + session quota,
     * and credits teacher's available earnings.
     */
    public function approveReceipt(int $id, Request $request): JsonResponse
    {
        $order = Order::with(['cohort', 'user'])->findOrFail($id);

        if ($order->status === Order::STATUS_COMPLETED) {
            return response()->json([
                'status' => 'notice',
                'message' => 'تم تفعيل هذا الوصل مسبقاً.',
                'data' => $this->formatPendingReceipt($order),
            ]);
        }

        $cohort = $order->cohort;
        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'الفوج المرتبط بهذا الطلب غير موجود.',
            ], 422);
        }

        $pricing = $cohort->resolvePackagePricing($order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE);

        DB::transaction(function () use ($order, $cohort, $pricing) {
            $order->update([
                'status' => Order::STATUS_COMPLETED,
                'paid_at' => now(),
                'subscription_ends_at' => now()->addDays(30),
                'rejection_reason' => null,
            ]);

            $includedQuota = max(1, (int) ($cohort->included_sessions_count ?? 8));
            $member = CohortMember::firstOrNew([
                'cohort_id' => $cohort->id,
                'student_id' => $order->user_id,
            ]);

            $isRenewal = (bool) ($order->payment_metadata['is_renewal'] ?? false)
                || ($member->exists && $member->status === 'active');

            $member->status = 'active';
            $member->package_type = $pricing['package_type'];
            $member->price_paid_dzd = $pricing['gross_amount'];
            $member->live_access = $isRenewal ? ($member->live_access || $pricing['live_access']) : $pricing['live_access'];
            $member->library_access = $isRenewal ? ($member->library_access || $pricing['library_access']) : $pricing['library_access'];
            $member->sessions_quota = $isRenewal
                ? ((int) ($member->sessions_quota ?? 0) + $includedQuota)
                : $includedQuota;
            $member->sessions_attended = $member->sessions_attended ?? 0;
            $member->joined_at = $member->joined_at ?? now();
            $member->ends_at = now()->addDays(30);
            $member->save();

            $cohort->recalculateEnrolledCount();

            TeacherEarning::firstOrCreate(
                ['order_id' => $order->id],
                [
                    'teacher_id' => $cohort->teacher_id,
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

            AppNotification::create([
                'user_id' => $order->user_id,
                'type' => 'subscription_approved',
                'title' => 'تم تأكيد اشتراكك وتفعيل حصصك ✅',
                'body' => "تمت مصادقة الإدارة على وصل الدفع لـ {$cohort->name}. رصيدك الآن {$member->sessions_quota} حصص.",
                'data' => [
                    'cohort_id' => $cohort->id,
                    'order_id' => $order->id,
                ],
            ]);

            if ($cohort->teacher_id) {
                AppNotification::create([
                    'user_id' => $cohort->teacher_id,
                    'type' => 'new_enrollment',
                    'title' => 'اشتراك مؤكد جديد في فوجك 🎓',
                    'body' => "اعتمدت الإدارة اشتراك {$order->user?->name} في {$cohort->name} (+{$pricing['teacher_net_amount']} دج).",
                    'data' => [
                        'cohort_id' => $cohort->id,
                        'order_id' => $order->id,
                    ],
                ]);
            }
        });

        Cache::forget("teacher:dashboard:{$cohort->teacher_id}");
        Cache::forget("student:dashboard:{$order->user_id}");

        return response()->json([
            'status' => 'success',
            'message' => 'تم التحقق من الوصل وتفعيل اشتراك التلميذ واحتساب مستحقات الأستاذ بنجاح.',
            'data' => $this->formatPendingReceipt($order->fresh(['user', 'cohort.teacher'])),
        ]);
    }

    /**
     * Admin rejects a student's payment receipt with an explicit reason.
     */
    public function rejectReceipt(int $id, Request $request): JsonResponse
    {
        $validated = $request->validate([
            'reason' => ['nullable', 'string', 'max:500'],
        ]);

        $order = Order::with('cohort')->findOrFail($id);
        $reason = trim((string) ($validated['reason'] ?? '')) ?: 'الوصل غير واضح أو المبلغ غير مطابق.';

        $order->update([
            'status' => Order::STATUS_FAILED,
            'rejection_reason' => $reason,
        ]);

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
            'data' => [
                'cohort_id' => $order->cohort_id,
                'order_id' => $order->id,
            ],
        ]);

        Cache::forget("student:dashboard:{$order->user_id}");

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض الوصل وإشعار التلميذ بالسبب.',
            'data' => $this->formatPendingReceipt($order->fresh(['user', 'cohort.teacher'])),
        ]);
    }

    private function formatPendingReceipt(Order $order): array
    {
        $cohort = $order->cohort;
        $pricing = $cohort
            ? $cohort->resolvePackagePricing($order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE)
            : ['teacher_net_amount' => 0.0, 'platform_fee' => 0.0];

        $packageLabels = [
            StudyCohort::PACKAGE_LIVE_ONLY => 'باقة الحصص فقط',
            StudyCohort::PACKAGE_LIBRARY_ONLY => 'باقة المكتبة الرقمية فقط',
            StudyCohort::PACKAGE_FULL_BUNDLE => 'الباقة المتكاملة (الحصص + المكتبة)',
        ];

        return [
            'id' => $order->id,
            'order_number' => $order->order_number,
            'reference_number' => $order->tx_reference ?: $order->order_number,
            'student_id' => $order->user?->student_id ?? ('STU_' . $order->user_id),
            'student_name' => $order->user?->name ?? 'تلميذ',
            'student_email' => $order->user?->email ?? '',
            'cohort_id' => $order->cohort_id,
            'cohort_name' => $cohort?->name ?? 'فوج دراسي',
            'teacher_name' => $cohort?->teacher?->name ?? 'أستاذ',
            'subject' => $cohort?->subject ?? 'مادة',
            'package_type' => $order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE,
            'package_name' => $packageLabels[$order->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE] ?? 'باقة الاشتراك',
            'price_dzd' => (float) $order->amount,
            'teacher_payout_dzd' => (float) ($pricing['teacher_net_amount'] ?? 0),
            'platform_commission_dzd' => (float) ($pricing['platform_fee'] ?? 0),
            'payment_method' => $order->payment_method ?? 'BaridiMob',
            'receipt_url' => $order->receipt_image_path ? '/storage/' . ltrim($order->receipt_image_path, '/') : null,
            'receipt_name' => $order->payment_metadata['original_filename'] ?? basename((string) $order->receipt_image_path),
            'status' => $order->status,
            'rejection_reason' => $order->rejection_reason,
            'submitted_at' => $order->created_at?->toIso8601String(),
        ];
    }
}
