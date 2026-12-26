<?php

namespace App\Services\Payments;

use App\Models\ClassroomSession;
use App\Models\Course;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Services\Admin\PlatformSettings;

/**
 * One thing a student pays for with a receipt: an offer of a cohort, a single extra session, or a
 * course. Its price, the platform's commission and who receives the money are fixed here, at the
 * moment the receipt is sent, and stored on the order.
 */
class PaidProduct
{
    private function __construct(
        public readonly string $type,
        public readonly string $title,
        public readonly array $pricing,
        public readonly ?int $teacherId,
        /** Columns that identify the product on the order; two pending receipts for the same are refused. */
        public readonly array $target,
        public readonly ?StudyCohort $cohort = null,
        public readonly ?ClassroomSession $session = null,
    ) {}

    /** @param float|null $shownPrice the price the student saw on the payment screen */
    public static function cohortOffer(StudyCohort $cohort, string $packageType, ?float $shownPrice = null): self
    {
        $pricing = $shownPrice !== null && $cohort->stillValidOldPrice($packageType, $shownPrice)
            ? $cohort->pricingForAmount($packageType, $shownPrice)
            : $cohort->resolvePackagePricing($packageType);

        return new self(
            $packageType,
            $cohort->name,
            $pricing + ['included_sessions_count' => $cohort->sessionsPerCycle()] + self::recipient($cohort),
            $cohort->teacher_id,
            ['cohort_id' => $cohort->id, 'classroom_session_id' => null],
            $cohort,
        );
    }

    public static function extraSession(ClassroomSession $session): self
    {
        $price = (float) $session->extra_price_dzd;
        $fee = round($price * StudyCohort::liveFeeRate(), 2);

        return new self(
            Order::PRODUCT_EXTRA_SESSION,
            "{$session->title} ({$session->cohort->name})",
            [
                'package_type' => Order::PRODUCT_EXTRA_SESSION,
                'gross_amount' => $price,
                'live_gross_amount' => $price,
                'library_gross_amount' => 0.0,
                'live_platform_fee' => $fee,
                'library_platform_fee' => 0.0,
                'platform_fee' => $fee,
                'teacher_net_amount' => round($price - $fee, 2),
            ] + self::recipient($session->cohort),
            $session->cohort->teacher_id,
            ['cohort_id' => $session->cohort_id, 'classroom_session_id' => $session->id],
            $session->cohort,
            $session,
        );
    }

    public static function course(Course $course, ?float $amount = null): self
    {
        $price = $amount ?? (float) $course->price;
        $fee = round($price * app(PlatformSettings::class)->float('commission.course_rate'), 2);

        return new self(
            Order::PRODUCT_COURSE,
            $course->title,
            [
                'package_type' => Order::PRODUCT_COURSE,
                'gross_amount' => $price,
                'live_gross_amount' => 0.0,
                'library_gross_amount' => 0.0,
                'live_platform_fee' => 0.0,
                'library_platform_fee' => 0.0,
                'platform_fee' => $fee,
                'teacher_net_amount' => round($price - $fee, 2),
            ] + self::recipient($course),
            $course->teacher_id,
            ['course_id' => $course->id],
        );
    }

    public function price(): float
    {
        return (float) $this->pricing['gross_amount'];
    }

    /** Who receives the money: the institution, or the teacher for their own cohorts and courses. */
    private static function recipient(StudyCohort|Course $source): array
    {
        return ['recipient_id' => $source->earningRecipientId(), 'institution_id' => $source->institution_id];
    }
}
