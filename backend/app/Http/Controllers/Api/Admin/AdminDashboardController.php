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
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\ReceiptReviewService;
use App\Services\CacheManagerService;
use App\Services\TeacherPayoutService;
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

        // 6. Pending Teacher Payout Requests (with full CCP & Bank details)
        $payoutService = app(TeacherPayoutService::class);
        $pendingPayouts = TeacherPayout::where('status', TeacherPayout::STATUS_REQUESTED)
            ->with('teacher:id,name,email,phone')
            ->orderByDesc('created_at')
            ->limit(25)
            ->get()
            ->map(fn (TeacherPayout $p) => $payoutService->formatPayout($p));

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
     * Approve a payout (two different staff members above the dual-approval threshold).
     */
    public function approvePayout(int $id, Request $request): JsonResponse
    {
        $payout = TeacherPayout::findOrFail($id);
        $result = app(PayoutReviewService::class)->approve($payout, $request->user(), $request->input('admin_notes'));

        return response()->json([
            'status' => 'success',
            'message' => $result['status'] === 'awaiting_second'
                ? 'تم تسجيل الموافقة الأولى. هذا المبلغ يحتاج موافقة ثانية من شخص آخر قبل التحويل.'
                : 'تم تأكيد تحويل المستحقات وإتمام عملية السحب بنجاح',
            'approval_stage' => $result['status'],
            'data' => app(TeacherPayoutService::class)->formatPayout($result['payout']),
        ]);
    }

    /**
     * Reject a teacher payout request.
     */
    public function rejectPayout(int $id, Request $request): JsonResponse
    {
        $request->validate(['reason' => ['nullable', 'string', 'max:500']]);
        $payout = TeacherPayout::findOrFail($id);
        $reason = trim((string) $request->input('reason', '')) ?: 'يرجى التحقق من رقم الحساب أو اسم البنك وإعادة المحاولة.';
        $updated = app(PayoutReviewService::class)->reject($payout, $reason, $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض طلب السحب وإرجاع الرصيد إلى حساب الأستاذ',
            'data' => app(TeacherPayoutService::class)->formatPayout($updated),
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
     * Approve a student's payment receipt: activates cohort access + session quota and credits
     * the teacher's earnings (once, even with concurrent clicks).
     */
    public function approveReceipt(int $id, Request $request): JsonResponse
    {
        $order = Order::findOrFail($id);
        $result = app(ReceiptReviewService::class)->approve($order, $request->user());

        if ($result['status'] === 'already') {
            return response()->json([
                'status' => 'notice',
                'message' => 'تم تفعيل هذا الوصل مسبقاً.',
                'data' => $this->formatPendingReceipt($result['order']),
            ]);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم التحقق من الوصل وتفعيل اشتراك التلميذ واحتساب مستحقات الأستاذ بنجاح.',
            'data' => $this->formatPendingReceipt($result['order']),
        ]);
    }

    /**
     * Reject a student's payment receipt with an explicit reason.
     */
    public function rejectReceipt(int $id, Request $request): JsonResponse
    {
        $validated = $request->validate([
            'reason' => ['nullable', 'string', 'max:500'],
        ]);

        $order = Order::findOrFail($id);
        $reason = trim((string) ($validated['reason'] ?? '')) ?: 'الوصل غير واضح أو المبلغ غير مطابق.';
        $updated = app(ReceiptReviewService::class)->reject($order, $reason, $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض الوصل وإشعار التلميذ بالسبب.',
            'data' => $this->formatPendingReceipt($updated),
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
            'receipt_url' => $order->receiptViewUrl(),
            'receipt_name' => $order->payment_metadata['original_filename'] ?? basename((string) $order->receipt_image_path),
            'status' => $order->status,
            'rejection_reason' => $order->rejection_reason,
            'submitted_at' => $order->created_at?->toIso8601String(),
        ];
    }

    /**
     * Real-time observability telemetry for load & stress testing (DB latency, cache, queues, RAM, disk).
     */
    public function telemetry(): JsonResponse
    {
        $dbStart = microtime(true);
        $dbOk = true;
        try {
            DB::select('SELECT 1');
        } catch (\Throwable) {
            $dbOk = false;
        }
        $dbLatencyMs = round((microtime(true) - $dbStart) * 1000, 2);

        $cacheStart = microtime(true);
        $cacheOk = true;
        try {
            Cache::put('pindo:telemetry_probe', 'ok', 15);
            $cacheOk = Cache::get('pindo:telemetry_probe') === 'ok';
        } catch (\Throwable) {
            $cacheOk = false;
        }
        $cacheLatencyMs = round((microtime(true) - $cacheStart) * 1000, 2);

        $jobsPending = \Illuminate\Support\Facades\Schema::hasTable('jobs')
            ? (int) DB::table('jobs')->count()
            : 0;
        $jobsFailed = \Illuminate\Support\Facades\Schema::hasTable('failed_jobs')
            ? (int) DB::table('failed_jobs')->count()
            : 0;

        $storageRoot = config('filesystems.disks.public.root', storage_path('app/public'));
        $diskFreeGb = is_dir($storageRoot) ? round((float) @disk_free_space($storageRoot) / (1024 * 1024 * 1024), 2) : null;
        $diskTotalGb = is_dir($storageRoot) ? round((float) @disk_total_space($storageRoot) / (1024 * 1024 * 1024), 2) : null;

        return response()->json([
            'status' => 'success',
            'timestamp' => now()->toIso8601String(),
            'database' => [
                'driver' => config('database.default'),
                'connected' => $dbOk,
                'latency_ms' => $dbLatencyMs,
                'users_count' => User::count(),
                'cohorts_count' => StudyCohort::count(),
                'active_sessions_count' => ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)->count(),
            ],
            'cache' => [
                'driver' => config('cache.default'),
                'healthy' => $cacheOk,
                'latency_ms' => $cacheLatencyMs,
            ],
            'queues' => [
                'connection' => config('queue.default'),
                'pending_jobs' => $jobsPending,
                'failed_jobs' => $jobsFailed,
            ],
            'runtime' => [
                'memory_mb' => round(memory_get_usage(true) / (1024 * 1024), 2),
                'peak_memory_mb' => round(memory_get_peak_usage(true) / (1024 * 1024), 2),
                'disk_free_gb' => $diskFreeGb,
                'disk_total_gb' => $diskTotalGb,
            ],
        ]);
    }
}
