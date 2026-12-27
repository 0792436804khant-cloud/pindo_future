<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Models\Order;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Services\TeacherPayoutService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class TeacherEarningsController extends Controller
{
    public function __construct(
        protected TeacherPayoutService $payoutService
    ) {}
    /**
     * Get instructor revenue summary, earnings breakdown, and payout history.
     */
    public function index(Request $request): JsonResponse
    {
        $teacher = $request->user();

        // 1. Aggregated Financial KPIs
        $earningsQuery = TeacherEarning::where('teacher_id', $teacher->id);

        $grossSales = (float) $earningsQuery->sum('gross_amount');
        $liveGrossSales = (float) (clone $earningsQuery)->sum('live_gross_amount');
        $libraryGrossSales = (float) (clone $earningsQuery)->sum('library_gross_amount');
        $livePlatformFees = (float) (clone $earningsQuery)->sum('live_platform_fee');
        $libraryPlatformFees = (float) (clone $earningsQuery)->sum('library_platform_fee');
        $platformFees = (float) $earningsQuery->sum('platform_fee');
        $totalNetEarned = (float) $earningsQuery->sum('net_amount');

        $availableBalance = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->sum('net_amount');

        $pendingPayoutBalance = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_PENDING)
            ->sum('net_amount');

        $completedPayoutBalance = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_PAID_OUT)
            ->sum('net_amount');

        $totalSalesCount = (clone $earningsQuery)->where('net_amount', '>', 0)->distinct()->count('order_id');

        // 2. Recent Sales Transactions
        $transactions = TeacherEarning::where('teacher_id', $teacher->id)
            ->with(['order.user', 'course', 'order.cohort'])
            ->orderBy('created_at', 'desc')
            ->limit(20)
            ->get()
            ->map(function (TeacherEarning $e) {
                return [
                    'id' => $e->id,
                    'order_number' => $e->order?->order_number,
                    'course_id' => $e->course_id,
                    'cohort_id' => $e->cohort_id,
                    'package_type' => $e->package_type ?? 'full_bundle',
                    'product_name' => Order::PRODUCT_LABELS[$e->package_type] ?? null,
                    'course_title' => $e->order?->cohort?->name ?? $e->course?->title ?? 'Course',
                    'student_name' => $e->order?->user?->name ?? 'Student',
                    'live_gross_amount' => (float) $e->live_gross_amount,
                    'library_gross_amount' => (float) $e->library_gross_amount,
                    'gross_amount' => $e->gross_amount,
                    'platform_fee' => $e->platform_fee,
                    'net_amount' => $e->net_amount,
                    'status' => $e->status,
                    'created_at' => $e->created_at->toIso8601String(),
                ];
            });

        // 3. Payout Disbursements
        $payouts = TeacherPayout::where('teacher_id', $teacher->id)
            ->with('teacher:id,name,email,phone')
            ->orderBy('created_at', 'desc')
            ->get()
            ->map(fn (TeacherPayout $p) => $this->payoutService->formatPayout($p));

        return response()->json([
            'status' => 'success',
            'summary' => [
                'gross_sales' => round($grossSales, 2),
                'live_gross_sales' => round($liveGrossSales, 2),
                'library_gross_sales' => round($libraryGrossSales, 2),
                'live_platform_fees' => round($livePlatformFees, 2),
                'library_platform_fees' => round($libraryPlatformFees, 2),
                'platform_fees' => round($platformFees, 2),
                'total_net_earned' => round($totalNetEarned, 2),
                'available_balance' => round($availableBalance, 2),
                'pending_payout' => round($pendingPayoutBalance, 2),
                // Waits for the answer to a student's complaint.
                'held_balance' => round((float) (clone $earningsQuery)->where('status', TeacherEarning::STATUS_HELD)->sum('net_amount'), 2),
                'paid_out' => round($completedPayoutBalance, 2),
                'total_sales_count' => $totalSalesCount,
                'revenue_split' => 'Live: 85%/15% • Library: 90%/10%',
            ],
            'payout_accounts' => $this->payoutService->getTeacherPayoutAccounts($teacher),
            'transactions' => $transactions,
            'payouts' => $payouts,
        ]);
    }

    /**
     * Save or update teacher's CCP / Bank transfer payout details.
     */
    public function savePayoutAccounts(Request $request): JsonResponse
    {
        $teacher = $request->user();

        $validated = $request->validate([
            'ccp_account' => ['nullable', 'string', 'max:80'],
            'bank_name' => ['nullable', 'string', 'max:120'],
            'bank_account_rib' => ['nullable', 'string', 'max:80'],
            'account_holder_name' => ['nullable', 'string', 'max:120'],
            'preferred_method' => ['nullable', 'string', 'in:ccp,baridimob,bank_transfer'],
        ]);

        if (empty(trim((string) ($validated['ccp_account'] ?? '')))
            && empty(trim((string) ($validated['bank_account_rib'] ?? '')))
        ) {
            return response()->json([
                'status' => 'error',
                'message' => 'يرجى إدخال رقم حساب CCP أو رقم الحساب البنكي (RIB) على الأقل.',
            ], 422);
        }

        if (! empty(trim((string) ($validated['bank_account_rib'] ?? '')))
            && empty(trim((string) ($validated['bank_name'] ?? '')))
        ) {
            return response()->json([
                'status' => 'error',
                'message' => 'يرجى تحديد اسم البنك الذي يعمل معه حسابك البنكي.',
            ], 422);
        }

        $saved = $this->payoutService->saveTeacherPayoutAccounts($teacher, $validated);

        return response()->json([
            'status' => 'success',
            'message' => 'تم حفظ بيانات حسابات السحب (CCP / البنك) بنجاح.',
            'payout_accounts' => $saved,
        ]);
    }

    /**
     * Request a payout disbursement of available earnings to CCP or Algerian Bank Account.
     */
    public function requestPayout(Request $request): JsonResponse
    {
        $teacher = $request->user();

        $validated = $request->validate([
            'amount' => 'required|numeric|min:1000.00',
            'payout_method' => 'nullable|string|in:ccp,baridimob,bank_transfer,stripe_connect,paypal',
            'destination_account' => 'nullable|string|max:120',
            'ccp_account' => 'nullable|string|max:80',
            'bank_name' => 'nullable|string|max:120',
            'bank_account_rib' => 'nullable|string|max:80',
            'account_holder_name' => 'nullable|string|max:120',
        ]);

        $method = $validated['payout_method'] ?? 'ccp';
        $ccp = trim((string) ($validated['ccp_account'] ?? ''));
        $bankName = trim((string) ($validated['bank_name'] ?? ''));
        $rib = trim((string) ($validated['bank_account_rib'] ?? ''));
        $dest = trim((string) ($validated['destination_account'] ?? ''));

        if ($method === 'bank_transfer') {
            if ($bankName === '' || ($rib === '' && $dest === '')) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'للسحب عبر الحساب البنكي، يرجى إدخال اسم البنك ورقم الحساب البنكي (RIB).',
                ], 422);
            }
        } elseif ($ccp === '' && $dest === '') {
            return response()->json([
                'status' => 'error',
                'message' => 'يرجى إدخال رقم حساب CCP والمفتاح (أو RIP بريدي موب) لإتمام طلب السحب.',
            ], 422);
        }

        $requestedAmount = (float) $validated['amount'];
        $availableBalance = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->sum('net_amount');

        if ($requestedAmount > $availableBalance) {
            return response()->json([
                'status' => 'error',
                'message' => "المبلغ المطلوب ({$requestedAmount} دج) يتجاوز رصيدك المتاح للسحب ({$availableBalance} دج).",
            ], 422);
        }

        try {
            $payout = $this->payoutService->submitRequest($teacher, $validated);
        } catch (\DomainException $e) {
            // Balance changed concurrently (re-checked under row lock inside the service).
            return response()->json([
                'status' => 'error',
                'message' => $e->getMessage(),
            ], 422);
        }

        return response()->json([
            'status' => 'success',
            'message' => "تم إرسال طلب السحب '{$payout->payout_reference}' بمبلغ {$payout->amount} دج إلى مركز التحكم الإداري بنجاح.",
            'payout' => $this->payoutService->formatPayout($payout->load('teacher:id,name,email,phone')),
        ], 201);
    }
}
