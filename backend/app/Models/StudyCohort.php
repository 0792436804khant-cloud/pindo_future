<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Str;

class StudyCohort extends Model
{
    use HasFactory;

    protected $table = 'study_cohorts';

    public const PACKAGE_LIVE_ONLY = 'live_only';
    public const PACKAGE_LIBRARY_ONLY = 'library_only';
    public const PACKAGE_FULL_BUNDLE = 'full_bundle';

    public const LIVE_PLATFORM_FEE_RATE = 0.15;
    public const LIBRARY_PLATFORM_FEE_RATE = 0.10;

    protected $fillable = [
        'cohort_code',
        'teacher_id',
        'name',
        'subject',
        'academic_level',
        'stream',
        'max_students',
        'enrolled_count',
        'monthly_price',
        'live_sessions_price',
        'library_price',
        'bundle_price',
        'include_library',
        'included_sessions_count',
        'extra_sessions_count',
        'extra_sessions_is_paid',
        'extra_session_price_dzd',
        'schedule',
        'is_active',
        'description',
        'track',
        'institution_id',
        'language',
        'cefr_level',
        'field',
        'level_label',
    ];

    protected $casts = [
        'max_students' => 'integer',
        'enrolled_count' => 'integer',
        'monthly_price' => 'float',
        'live_sessions_price' => 'float',
        'library_price' => 'float',
        'bundle_price' => 'float',
        'include_library' => 'boolean',
        'included_sessions_count' => 'integer',
        'extra_sessions_count' => 'integer',
        'extra_sessions_is_paid' => 'boolean',
        'extra_session_price_dzd' => 'float',
        'schedule' => 'array',
        'is_active' => 'boolean',
    ];

    protected static function boot()
    {
        parent::boot();

        // Recordings, materials and chat rows go by cascade; their files must go too.
        static::deleting(function (StudyCohort $cohort) {
            $cleanup = app(\App\Services\MediaCleanupService::class);
            $cleanup->deleteAfterCommit($cleanup->filesOfCohort($cohort));
        });

        static::creating(function (StudyCohort $cohort) {
            if (empty($cohort->cohort_code)) {
                $cohort->cohort_code = 'COHORT_' . strtoupper(Str::random(8));
            }
        });
    }

    /**
     * Teacher hosting this study cohort.
     */
    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'teacher_id');
    }

    /**
     * Memberships in this cohort.
     */
    public function members(): HasMany
    {
        return $this->hasMany(CohortMember::class, 'cohort_id');
    }

    /**
     * Enrolled students in this cohort.
     */
    public function students(): BelongsToMany
    {
        return $this->belongsToMany(User::class, 'cohort_members', 'cohort_id', 'student_id')
            ->withPivot(['status', 'joined_at'])
            ->withTimestamps();
    }

    /**
     * Classroom sessions bound to this cohort.
     */
    /** The language school or academy this cohort belongs to; null for a teacher's own cohort. */
    public function institution(): BelongsTo
    {
        return $this->belongsTo(Institution::class);
    }

    /** The money of an institution's cohort goes to the institution, otherwise to its teacher. */
    public function belongsToInstitution(): bool
    {
        return $this->institution_id !== null;
    }

    /** The account that receives this cohort's money: the institution owner, or the teacher. */
    public function earningRecipientId(): ?int
    {
        if ($this->institution_id !== null) {
            $ownerId = $this->institution?->owner_id;
            if ($ownerId !== null) {
                return $ownerId;
            }
        }

        return $this->teacher_id;
    }

    public function sessions(): HasMany
    {
        return $this->hasMany(ClassroomSession::class, 'cohort_id');
    }

    /**
     * Recorded live sessions in the cohort library.
     */
    public function recordings(): HasMany
    {
        return $this->hasMany(SessionRecording::class, 'cohort_id');
    }

    /**
     * Educational materials & PDFs attached to this cohort.
     */
    public function materials(): HasMany
    {
        return $this->hasMany(CohortMaterial::class, 'cohort_id');
    }

    /**
     * Check if cohort has reached max capacity.
     */
    public function isFull(): bool
    {
        return $this->enrolled_count >= $this->max_students;
    }

    /**
     * Check if a specific student is an active member.
     */
    public function hasStudent(int $studentId): bool
    {
        return $this->members()
            ->where('student_id', $studentId)
            ->where('status', 'active')
            ->exists();
    }

    /**
     * Recalculate and update the enrolled students count.
     */
    public function recalculateEnrolledCount(): int
    {
        $count = $this->members()->where('status', 'active')->count();
        $this->update(['enrolled_count' => $count]);
        return $count;
    }

    /** Commission on live sessions: the panel setting, or the historical 15%. */
    public static function liveFeeRate(): float
    {
        $rate = app(\App\Services\Admin\PlatformSettings::class)->float('commission.live_rate');

        return ($rate >= 0 && $rate < 1) ? $rate : self::LIVE_PLATFORM_FEE_RATE;
    }

    /** Commission on the digital library: the panel setting, or the historical 10%. */
    public static function libraryFeeRate(): float
    {
        $rate = app(\App\Services\Admin\PlatformSettings::class)->float('commission.library_rate');

        return ($rate >= 0 && $rate < 1) ? $rate : self::LIBRARY_PLATFORM_FEE_RATE;
    }

    public function libraryPrice(): float
    {
        return $this->include_library ? (float) $this->library_price : 0.0;
    }

    /**
     * Price of the live sessions alone; 0 when they are not sold (a teacher who sells only the
     * library). Cohorts from before separate prices keep their price in monthly_price.
     */
    public function livePrice(): float
    {
        if ($this->live_sessions_price > 0) {
            return (float) $this->live_sessions_price;
        }
        if ($this->libraryPrice() > 0 && $this->bundle_price > 0) {
            return max(0.0, round($this->bundle_price - $this->libraryPrice(), 2));
        }

        return (float) $this->monthly_price;
    }

    public function isFree(): bool
    {
        return $this->resolvePackagePricing()['gross_amount'] <= 0;
    }

    /** Whether a student can take this package here. Live sessions without a price are not for sale. */
    public function sellsPackage(string $packageType): bool
    {
        return match ($packageType) {
            self::PACKAGE_LIVE_ONLY => $this->livePrice() > 0 || $this->isFree(),
            self::PACKAGE_LIBRARY_ONLY => (bool) $this->include_library,
            default => true,
        };
    }

    /**
     * The split of an amount really paid. For receipts sent before the price was frozen on the
     * order, when the cohort's price has changed since.
     */
    public function pricingForAmount(string $packageType, float $amount): array
    {
        $pricing = $this->resolvePackagePricing($packageType);
        if (abs($pricing['gross_amount'] - $amount) < 0.01) {
            return $pricing;
        }

        $parts = $pricing['live_gross_amount'] + $pricing['library_gross_amount'];
        $liveShare = $parts > 0
            ? $pricing['live_gross_amount'] / $parts
            : ($pricing['package_type'] === self::PACKAGE_LIBRARY_ONLY ? 0 : 1);
        $live = round($amount * $liveShare, 2);
        $library = round($amount - $live, 2);
        $liveFee = round($live * self::liveFeeRate(), 2);
        $libraryFee = round($library * self::libraryFeeRate(), 2);
        $fee = round($liveFee + $libraryFee, 2);

        return array_merge($pricing, [
            'gross_amount' => round($amount, 2),
            'live_gross_amount' => $live,
            'library_gross_amount' => $library,
            'live_platform_fee' => $liveFee,
            'library_platform_fee' => $libraryFee,
            'platform_fee' => $fee,
            'teacher_net_amount' => round($amount - $fee, 2),
        ]);
    }

    /**
     * Resolve authoritative package pricing & platform/teacher split breakdown for a cohort.
     * - live_only: 15% platform fee on live price / 85% teacher
     * - library_only: 10% platform fee on library price / 90% teacher
     * - full_bundle: (15% of live price + 10% of library price) subtracted from bundle price
     */
    public function resolvePackagePricing(string $packageType = self::PACKAGE_FULL_BUNDLE): array
    {
        $livePrice = $this->livePrice();
        $libPrice = $this->libraryPrice();
        $bundlePrice = (float) ($this->bundle_price > 0 ? $this->bundle_price : ($livePrice + $libPrice));

        if ($packageType === self::PACKAGE_LIVE_ONLY) {
            $gross = $livePrice;
            $liveGross = $gross;
            $libraryGross = 0.0;
            $liveFee = round($gross * self::liveFeeRate(), 2);
            $libraryFee = 0.0;
            $liveAccess = true;
            $libraryAccess = false;
        } elseif ($packageType === self::PACKAGE_LIBRARY_ONLY) {
            $gross = $libPrice > 0 ? $libPrice : $bundlePrice;
            $liveGross = 0.0;
            $libraryGross = $gross;
            $liveFee = 0.0;
            $libraryFee = round($gross * self::libraryFeeRate(), 2);
            $liveAccess = false;
            $libraryAccess = true;
        } else {
            $packageType = self::PACKAGE_FULL_BUNDLE;
            $gross = $bundlePrice > 0 ? $bundlePrice : ($livePrice + $libPrice);
            $liveGross = $livePrice;
            $libraryGross = $libPrice;
            $liveFee = round($livePrice * self::liveFeeRate(), 2);
            $libraryFee = round($libPrice * self::libraryFeeRate(), 2);
            $liveAccess = true;
            $libraryAccess = $this->include_library;
        }

        $platformFee = min($gross, round($liveFee + $libraryFee, 2));
        $teacherNet = max(0.0, round($gross - $platformFee, 2));

        return [
            'package_type' => $packageType,
            'gross_amount' => round($gross, 2),
            'live_gross_amount' => round($liveGross, 2),
            'library_gross_amount' => round($libraryGross, 2),
            'live_platform_fee' => $liveFee,
            'library_platform_fee' => $libraryFee,
            'platform_fee' => $platformFee,
            'teacher_net_amount' => $teacherNet,
            'live_access' => $liveAccess,
            'library_access' => $libraryAccess,
        ];
    }
}
