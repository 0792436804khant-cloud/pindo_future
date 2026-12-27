<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Admin\TeacherReviewService;
use App\Services\BilingualTaxonomyService;
use App\Services\CacheManagerService;
use App\Services\TeacherPayoutService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;
use Illuminate\Support\Facades\File;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Illuminate\View\View;

class AdminPanelController extends Controller
{
    /**
     * The admin pages moved to the control center (/control), which has two-factor login, staff
     * roles and the audit log. The old addresses keep working as redirects.
     */
    public function loginView(): RedirectResponse
    {
        return redirect('/control/login');
    }

    public function loginSubmit(): RedirectResponse
    {
        return redirect('/control/login');
    }

    public function logout(Request $request): RedirectResponse
    {
        Auth::logout();
        $request->session()->invalidate();
        $request->session()->regenerateToken();

        return redirect('/control/login');
    }

    public function dashboardView(): RedirectResponse
    {
        return redirect('/control');
    }

    /**
     * Live Polling Telemetry Payload for Operations Room (3-5s Polling).
     */
    public function telemetry(Request $request): JsonResponse
    {
        // 1. System Health Telemetry
        $dbConnected = true;
        try {
            DB::connection()->getPdo();
        } catch (\Throwable $e) {
            $dbConnected = false;
        }

        $storageLinkActive = File::exists(public_path('storage'));
        $isHttps = $request->isSecure() || $request->header('x-forwarded-proto') === 'https';

        // 2. High-Level Metrics
        $totalStudents = User::where('role', 'student')->count();
        $totalTeachers = User::where('role', 'teacher')->count();
        $verifiedTeachers = User::where('role', 'teacher')->where('is_verified', true)->count();
        $pendingTeachersCount = User::where('role', 'teacher')->where('verification_status', 'pending')->count();
        $activeSessionsCount = ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)->count();
        $totalCohorts = StudyCohort::count();

        // 3. Financial Metrics (With Live Sessions vs Digital Library Split)
        $grossRevenue = (float) TeacherEarning::sum('gross_amount');
        $liveGrossRevenue = (float) TeacherEarning::sum('live_gross_amount');
        $libraryGrossRevenue = (float) TeacherEarning::sum('library_gross_amount');
        $livePlatformFee = (float) TeacherEarning::sum('live_platform_fee');
        $libraryPlatformFee = (float) TeacherEarning::sum('library_platform_fee');
        $platformFee = (float) TeacherEarning::sum('platform_fee');
        $teacherNet = (float) TeacherEarning::sum('net_amount');

        $pendingSubscriptionsQuery = Order::where('status', Order::STATUS_PENDING);
        $pendingSubscriptionsCount = $pendingSubscriptionsQuery->count();
        $pendingSubscriptionsSum = (float) $pendingSubscriptionsQuery->sum('amount');

        $payoutService = app(TeacherPayoutService::class);
        $pendingPayoutsQuery = TeacherPayout::where('status', TeacherPayout::STATUS_REQUESTED);
        $pendingPayoutsCount = $pendingPayoutsQuery->count();
        $pendingPayoutsSum = (float) $pendingPayoutsQuery->sum('amount');
        $pendingPayouts = TeacherPayout::where('status', TeacherPayout::STATUS_REQUESTED)
            ->with('teacher:id,name,email,phone')
            ->orderByDesc('created_at')
            ->limit(25)
            ->get()
            ->map(fn (TeacherPayout $p) => $payoutService->formatPayout($p));

        // 4. Pending Teacher KYC Applications
        $pendingTeachers = User::where('role', 'teacher')
            ->where('verification_status', 'pending')
            ->orderByDesc('created_at')
            ->limit(15)
            ->get()
            ->map(function ($teacher) {
                $wilayaInfo = BilingualTaxonomyService::resolveWilaya($teacher->wilaya ?? 16);
                return [
                    'id' => $teacher->id,
                    'name' => $teacher->name,
                    'email' => $teacher->email,
                    'phone' => $teacher->phone,
                    'teacher_id' => $teacher->teacher_id ?? 'TCH_' . $teacher->id,
                    'wilaya_ar' => $wilayaInfo['arabic'] ?? 'الجزائر العاصمة',
                    'wilaya_fr' => $wilayaInfo['french'] ?? 'Alger',
                    'academic_phase' => $teacher->academic_level ?? 'التعليم الثانوي (Lycée)',
                    'subjects' => is_array($teacher->teaching_subjects) ? implode(', ', $teacher->teaching_subjects) : ($teacher->teaching_subjects ?? 'غير محددة'),
                    'document_url' => $teacher->diploma_preview_url ?: ($teacher->national_id_or_diploma ? asset('storage/' . $teacher->national_id_or_diploma) : null),
                    'created_at_human' => $teacher->created_at?->diffForHumans() ?? 'الآن',
                ];
            });

        // 5. Pending BaridiMob Subscriptions (With Idempotency & Fraud Alerts)
        $pendingSubscriptions = Order::where('status', Order::STATUS_PENDING)
            ->with(['user', 'course', 'cohort'])
            ->orderByDesc('created_at')
            ->limit(15)
            ->get()
            ->map(function ($order) {
                // Fraud Check: Check if receipt hash was submitted elsewhere
                $isDuplicate = false;
                if (!empty($order->receipt_hash)) {
                    $isDuplicate = Order::where('receipt_hash', $order->receipt_hash)
                        ->where('id', '!=', $order->id)
                        ->exists();
                }

                return [
                    'id' => $order->id,
                    'order_number' => $order->order_number,
                    'student_name' => $order->user?->name ?? 'طالب',
                    'student_email' => $order->user?->email ?? '-',
                    'student_phone' => $order->user?->phone,
                    'course_title' => $order->cohort?->name ?? $order->course?->title ?? 'باقة الاشتراك',
                    'package_type' => $order->package_type,
                    'amount' => (float) $order->amount,
                    'currency' => $order->currency,
                    'payment_method' => $order->payment_method ?? 'BaridiMob',
                    'tx_reference' => $order->tx_reference ?? ('BM_' . substr($order->order_number, -6)),
                    'receipt_image' => $order->receiptViewUrl(),
                    'is_fraud_suspect' => $isDuplicate,
                    'submitted_at_human' => $order->created_at?->diffForHumans() ?? 'الآن',
                ];
            });

        // 6. Active Live Classroom Rooms (SFU Telemetry)
        $activeSessions = ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)
            ->with(['teacher', 'cohort'])
            ->orderByDesc('created_at')
            ->limit(10)
            ->get()
            ->map(function ($session) {
                $liveCount = ClassroomAttendance::where('session_id', $session->session_id)
                    ->whereNull('left_at')
                    ->count();

                return [
                    'id' => $session->id,
                    'session_uuid' => $session->session_id ?? ('SES_' . $session->id),
                    'teacher_name' => $session->teacher?->name ?? 'الأستاذ',
                    'title' => $session->title ?? 'حصة تقوية مباشرة',
                    'subject' => $session->cohort?->subject ?? 'عام',
                    'student_count' => $liveCount,
                    'duration_minutes' => $session->started_at ? $session->started_at->diffInMinutes(now()) : ($session->created_at ? $session->created_at->diffInMinutes(now()) : 0),
                    'drm_protected' => true,
                ];
            });

        $queueOperational = true;
        if (config('queue.default') === 'redis') {
            try {
                \Illuminate\Support\Facades\Redis::connection()->ping();
            } catch (\Throwable $e) {
                $queueOperational = false;
            }
        }

        return response()->json([
            'status' => 'success',
            'timestamp' => now()->toIso8601String(),
            'server_time' => now()->format('Y-m-d H:i:s'),
            'health' => [
                'database' => $dbConnected ? 'OPERATIONAL' : 'DEGRADED',
                'https_secured' => $isHttps,
                'storage_symlink' => $storageLinkActive ? 'ACTIVE' : 'BROKEN',
                'queue_worker' => $queueOperational ? 'ACTIVE' : 'DEGRADED',
            ],
            'kpis' => [
                'total_students' => $totalStudents,
                'total_teachers' => $totalTeachers,
                'verified_teachers' => $verifiedTeachers,
                'pending_teachers_count' => $pendingTeachersCount,
                'active_sessions_count' => $activeSessionsCount,
                'total_cohorts' => $totalCohorts,
                'gross_revenue' => $grossRevenue,
                'live_gross_revenue' => $liveGrossRevenue,
                'library_gross_revenue' => $libraryGrossRevenue,
                'live_platform_fee' => $livePlatformFee,
                'library_platform_fee' => $libraryPlatformFee,
                'platform_fee' => $platformFee,
                'teacher_net' => $teacherNet,
                'pending_subscriptions_count' => $pendingSubscriptionsCount,
                'pending_subscriptions_sum' => $pendingSubscriptionsSum,
                'pending_payouts_count' => $pendingPayoutsCount,
                'pending_payouts_sum' => $pendingPayoutsSum,
            ],
            'pending_teachers' => $pendingTeachers,
            'pending_subscriptions' => $pendingSubscriptions,
            'pending_payouts' => $pendingPayouts,
            'active_sessions' => $activeSessions,
        ]);
    }

    public function approveTeacher(int $id, Request $request): JsonResponse
    {
        $service = app(TeacherReviewService::class);
        $service->approve($service->findTeacher($id), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم توثيق الأستاذ بنجاح ومنحه شارة الاعتماد الرسمية.',
        ]);
    }

    public function rejectTeacher(int $id, Request $request): JsonResponse
    {
        $request->validate(['reason' => 'required|string|min:5|max:500']);
        $service = app(TeacherReviewService::class);
        $service->reject($service->findTeacher($id), (string) $request->input('reason'), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض الملف وإشعار الأستاذ بالسبب لتصحيحه فوراً.',
        ]);
    }

    public function approveSubscription(int $id, Request $request): JsonResponse
    {
        $received = $request->validate(...ReceiptReviewService::RECEIVED_RULE)['received_amount'];
        $result = app(ReceiptReviewService::class)->approve(Order::findOrFail($id), $request->user(), received: (float) $received);

        return response()->json([
            'status' => $result['status'] === 'already' ? 'notice' : 'success',
            'message' => $result['status'] === 'already'
                ? 'تم تفعيل هذا الوصل مسبقاً.'
                : 'تم تأكيد وصل الدفع وتفعيل اشتراك التلميذ بنجاح.',
        ]);
    }

    public function rejectSubscription(int $id, Request $request): JsonResponse
    {
        $request->validate(['reason' => 'required|string|min:5|max:500']);
        app(ReceiptReviewService::class)->reject(Order::findOrFail($id), (string) $request->input('reason'), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض الوصل وإرسال التنبيه إلى الطالب.',
        ]);
    }

    public function terminateSession(int $id, Request $request): JsonResponse
    {
        $session = ClassroomSession::findOrFail($id);
        $reason = trim((string) $request->input('reason', '')) ?: 'إيقاف طارئ من مركز العمليات.';
        app(LiveOpsService::class)->terminate($session, $reason, $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم إيقاف الحصة المباشرة فوراً وقطع البث عبر زر الطوارئ.',
        ]);
    }

    public function approvePayout(int $id, Request $request): JsonResponse
    {
        $result = app(PayoutReviewService::class)->approve(TeacherPayout::findOrFail($id), $request->user(), $request->input('admin_notes'));

        return response()->json([
            'status' => 'success',
            'approval_stage' => $result['status'],
            'message' => $result['status'] === 'awaiting_second'
                ? 'تم تسجيل الموافقة الأولى. يحتاج هذا المبلغ موافقة ثانية من شخص آخر.'
                : 'تم تأكيد تحويل مستحقات الأستاذ (' . $result['payout']->payout_reference . ') وإشعاره فوراً.',
        ]);
    }

    public function rejectPayout(int $id, Request $request): JsonResponse
    {
        $request->validate(['reason' => 'required|string|min:5|max:500']);
        app(PayoutReviewService::class)->reject(TeacherPayout::findOrFail($id), (string) $request->input('reason'), $request->user());

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفض طلب السحب وإرجاع الرصيد إلى حساب الأستاذ مع إشعاره بالسبب.',
        ]);
    }
}
