<?php

namespace App\Services;

use App\Models\Course;
use App\Models\CreditLedger;
use App\Models\Enrollment;
use App\Models\Order;
use App\Models\TeacherEarning;
use App\Models\User;
use Exception;
use Illuminate\Contracts\Cache\LockTimeoutException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

class PaymentGatewayService
{
    /**
     * Platform revenue split constants.
     */
    public const TEACHER_SHARE_PERCENTAGE = 80.0;
    public const PLATFORM_FEE_PERCENTAGE = 20.0;

    /**
     * Process checkout charge for a course.
     *
     * @param User $student
     * @param Course $course
     * @param array $paymentDetails
     * @return Order
     * @throws Exception
     */
    public function chargeCourse(User $student, Course $course, array $paymentDetails): Order
    {
        if (! $this->cardPaymentsEnabled()) {
            throw new Exception('الدفع بالبطاقة غير متاح حالياً. يرجى استعمال الدفع بوصل بريدي موب / CCP.');
        }

        $amount = (float) $course->price;

        if ($amount < 0) {
            throw new Exception('Invalid course price.');
        }

        // 1. Validate payment card details (Simulated / Stripe test token)
        $cardNumber = preg_replace('/\D/', '', $paymentDetails['card_number'] ?? '4242424242424242');
        $expMonth = (int) ($paymentDetails['exp_month'] ?? 12);
        $expYear = (int) ($paymentDetails['exp_year'] ?? 2028);
        $cvc = (string) ($paymentDetails['cvc'] ?? '123');

        if (strlen($cardNumber) < 13 || strlen($cardNumber) > 19) {
            throw new Exception('Invalid card number. Please provide a valid 16-digit payment card.');
        }

        if ($expMonth < 1 || $expMonth > 12) {
            throw new Exception('Invalid card expiration month.');
        }

        $currentYear = (int) date('Y');
        $currentMonth = (int) date('m');
        if ($expYear < $currentYear || ($expYear === $currentYear && $expMonth < $currentMonth)) {
            throw new Exception('The payment card has expired.');
        }

        if (strlen($cvc) < 3 || strlen($cvc) > 4) {
            throw new Exception('Invalid security code (CVC).');
        }

        // Detect card brand
        $cardBrand = 'Visa';
        if (str_starts_with($cardNumber, '5')) {
            $cardBrand = 'Mastercard';
        } elseif (str_starts_with($cardNumber, '3')) {
            $cardBrand = 'American Express';
        }

        $last4 = substr($cardNumber, -4);
        $chargeId = 'ch_' . strtolower(Str::random(24));

        // 2. Execute transaction atomically
        return DB::transaction(function () use ($student, $course, $cardBrand, $last4, $chargeId) {
            $this->lockBuyer($student, $course);

            return $this->grantCourse($student, $course, 'card', $chargeId, [
                'brand' => $cardBrand,
                'last4' => $last4,
                'gateway' => 'stripe_simulator',
                'charge_id' => $chargeId,
            ], "Course enrollment credits for '{$course->title}'");
        });
    }

    /**
     * Redeem an Academic Voucher Code for instant student enrollment & session credits.
     * Essential for Algerian students subscribing via school cards / prepaid vouchers.
     */
    public function redeemVoucher(User $student, Course $course, string $voucherCode): Order
    {
        $code = strtoupper(trim($voucherCode));

        // Only platform-issued codes (configured in PAYMENT_VOUCHER_CODES) are accepted.
        $issuedCodes = (array) config('payments.voucher_codes', []);
        if (strlen($code) < 4 || ! in_array($code, $issuedCodes, true)) {
            throw new Exception('رمز التفعيل غير صالح. يرجى التأكد من الرمز المسلّم من طرف المنصة.');
        }

        // Two students may type the same code at the same moment: the second waits, then finds it used.
        try {
            return Cache::lock('payment-voucher:' . sha1($code), 30)
                ->block(5, fn () => $this->useVoucher($student, $course, $code));
        } catch (LockTimeoutException) {
            throw new Exception('هذا الرمز قيد الاستعمال الآن. أعد المحاولة بعد لحظات.');
        }
    }

    private function useVoucher(User $student, Course $course, string $code): Order
    {
        return DB::transaction(function () use ($student, $course, $code) {
            $this->lockBuyer($student, $course);

            if (Order::where('payment_method', 'activation_voucher')
                ->where('status', Order::STATUS_COMPLETED)
                ->where('payment_metadata->voucher_code', $code)
                ->exists()) {
                throw new Exception('رمز التفعيل هذا مستعمل من قبل. كل رمز صالح لمرة واحدة.');
            }

            $chargeId = 'vouch_' . strtolower(Str::random(20));

            return $this->grantCourse($student, $course, 'activation_voucher', $chargeId, [
                'voucher_code' => $code,
                'gateway' => 'academic_voucher_system',
                'charge_id' => $chargeId,
            ], "Voucher activation credits for '{$course->title}' ($code)");
        });
    }

    /** One purchase at a time per student, and never a course they already have. */
    private function lockBuyer(User $student, Course $course): void
    {
        User::whereKey($student->id)->lockForUpdate()->first();

        if (Enrollment::where('user_id', $student->id)->where('course_id', $course->id)
            ->whereIn('status', [Enrollment::STATUS_ACTIVE, Enrollment::STATUS_COMPLETED])
            ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()))
            ->exists()) {
            throw new Exception('أنت مسجل في هذه الدورة من قبل، ولا حاجة إلى الدفع مرة أخرى.');
        }
    }

    /** The paid order, the teacher's share, the enrolment and the session credits. Inside lockBuyer's transaction. */
    private function grantCourse(User $student, Course $course, string $method, string $chargeId, array $metadata, string $note): Order
    {
        $amount = (float) $course->price;
        $platformFee = round($amount * (self::PLATFORM_FEE_PERCENTAGE / 100), 2);

        $order = Order::create([
            'user_id' => $student->id,
            'course_id' => $course->id,
            'package_type' => Order::PRODUCT_COURSE,
            'amount' => $amount,
            'currency' => 'DZD',
            'status' => Order::STATUS_COMPLETED,
            'payment_method' => $method,
            'gateway_transaction_id' => $chargeId,
            'payment_metadata' => $metadata,
            'paid_at' => now(),
        ]);

        TeacherEarning::create([
            'teacher_id' => $course->earningRecipientId(),
            'institution_id' => $course->institution_id,
            'order_id' => $order->id,
            'course_id' => $course->id,
            'package_type' => Order::PRODUCT_COURSE,
            'gross_amount' => $amount,
            'platform_fee' => $platformFee,
            'net_amount' => round($amount - $platformFee, 2),
            'status' => TeacherEarning::STATUS_AVAILABLE,
        ]);

        $enrollment = Enrollment::firstOrNew(['user_id' => $student->id, 'course_id' => $course->id], ['progress_percentage' => 0]);
        $enrollment->fill(['status' => Enrollment::STATUS_ACTIVE, 'enrolled_at' => now(), 'ends_at' => null])->save();

        $sessionCredits = 4;
        CreditLedger::create([
            'student_id' => $student->id,
            'order_id' => $order->id,
            'type' => 'credit_purchase',
            'credits_amount' => $sessionCredits,
            'balance_after' => CreditLedger::getStudentBalance($student->id) + $sessionCredits,
            'notes' => $note,
        ]);

        return $order->load(['course.teacher', 'earning']);
    }

    /**
     * Whether the (simulated) card checkout is allowed in this environment.
     */
    public function cardPaymentsEnabled(): bool
    {
        return (bool) config('payments.card_simulator_enabled', false);
    }
}
