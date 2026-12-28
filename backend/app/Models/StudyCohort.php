<?php

namespace App\Models;

use App\Services\Admin\AdminActionException;
use App\Services\Cohorts\FreeCohortService;
use App\Services\Teachers\TeacherFollowService;
use App\Support\CohortOffers;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Support\Str;

class StudyCohort extends Model
{
    use HasFactory;

    protected $table = 'study_cohorts';

    public const PACKAGE_LIVE_ONLY = 'live_only';
    public const PACKAGE_LIBRARY_ONLY = 'library_only';
    public const PACKAGE_FULL_BUNDLE = 'full_bundle';

    public const PACKAGES = [self::PACKAGE_LIVE_ONLY, self::PACKAGE_LIBRARY_ONLY, self::PACKAGE_FULL_BUNDLE];

    public const LIVE_PLATFORM_FEE_RATE = 0.15;
    public const LIBRARY_PLATFORM_FEE_RATE = 0.10;

    /** Set while saving a form that names the offers it sells (see CohortOffers::fill). */
    public bool $offersAreExplicit = false;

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
        'sells_live',
        'live_sessions_price',
        'sells_library',
        'library_price',
        'sells_bundle',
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

    // The state of the free offers is for the owner only (FreeCohortService::state).
    protected $hidden = ['previous_offers', 'free_status', 'free_max_students', 'free_until', 'followers_told_at'];

    protected $casts = [
        'max_students' => 'integer',
        'enrolled_count' => 'integer',
        'monthly_price' => 'float',
        'sells_live' => 'boolean',
        'sells_library' => 'boolean',
        'sells_bundle' => 'boolean',
        'previous_offers' => 'array',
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
        'free_max_students' => 'integer',
        'free_until' => 'date',
        'followers_told_at' => 'datetime',
    ];

    protected static function boot()
    {
        parent::boot();

        // Recordings, materials and chat rows go by cascade; their files must go too.
        static::deleting(function (StudyCohort $cohort) {
            $cleanup = app(\App\Services\MediaCleanupService::class);
            $cleanup->deleteAfterCommit($cleanup->filesOfCohort($cohort));
        });

        static::saving(function (StudyCohort $cohort) {
            CohortOffers::sync($cohort);
            FreeCohortService::mark($cohort);
        });
        static::saved(function (StudyCohort $cohort) {
            app(FreeCohortService::class)->follow($cohort);
            TeacherFollowService::announceWhenSaved($cohort);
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

    /** Whether a student can buy (or join, when it is free) this offer here. */
    public function sellsPackage(string $packageType): bool
    {
        $flag = CohortOffers::COLUMNS[$packageType][0] ?? null;

        return $flag !== null && (bool) $this->{$flag};
    }

    /** Price of an offer; null when it is not sold. */
    public function priceOf(string $packageType): ?float
    {
        return $this->sellsPackage($packageType) ? (float) $this->{CohortOffers::COLUMNS[$packageType][1]} : null;
    }

    /** The price shown when there is room for one only: everything together, else the single offer. */
    public function mainPrice(): float
    {
        return $this->priceOf(self::PACKAGE_FULL_BUNDLE)
            ?? $this->priceOf(self::PACKAGE_LIVE_ONLY)
            ?? $this->priceOf(self::PACKAGE_LIBRARY_ONLY)
            ?? 0.0;
    }

    /** Nothing to pay here, whatever the student takes. */
    public function isFree(): bool
    {
        return (float) $this->live_sessions_price + (float) $this->library_price + (float) $this->bundle_price <= 0;
    }

    /**
     * The offers with price 0. They are entered by a request, once the administration agreed.
     *
     * @return list<string>
     */
    public function freePackages(bool $original = false): array
    {
        $value = fn (string $column) => $original ? $this->getOriginal($column) : $this->{$column};

        return array_values(array_filter(
            self::PACKAGES,
            fn (string $package) => $value(CohortOffers::COLUMNS[$package][0]) && (float) $value(CohortOffers::COLUMNS[$package][1]) <= 0
        ));
    }

    /** The administration agreed to the free offers, and the agreed time is not over. */
    public function freeEntryOpen(): bool
    {
        return $this->free_status === CohortFreeAgreement::APPROVED
            && ($this->free_until === null || $this->free_until->endOfDay()->isFuture());
    }

    /** Places left for students who enter without paying: the cohort's, and those agreed on. */
    public function freePlacesLeft(): int
    {
        $left = (int) $this->max_students - (int) $this->enrolled_count;
        if ($this->free_max_students !== null) {
            $inside = $this->isFree()
                ? (int) $this->enrolled_count
                : $this->members()->where('status', 'active')->where('price_paid_dzd', '<=', 0)->count();
            $left = min($left, $this->free_max_students - $inside);
        }

        return max(0, $left);
    }

    /** What students may find: a cohort with only free offers is hidden until it is approved. */
    public function scopeOpenToStudents(Builder $query): Builder
    {
        return $query->where('is_active', true)->where(fn (Builder $q) => $q
            ->whereNull('free_status')
            ->orWhereRaw('(live_sessions_price + library_price + bundle_price) > 0')
            ->orWhere(fn (Builder $q) => $q->where('free_status', CohortFreeAgreement::APPROVED)
                ->where(fn (Builder $q) => $q->whereNull('free_until')->orWhereDate('free_until', '>=', today()))));
    }

    /** Open to students, and its school or academy (if any) is approved: what lists and pages show. */
    public function scopeListed(Builder $query): Builder
    {
        return $query->openToStudents()->where(fn (Builder $q) => $q->whereNull('institution_id')
            ->orWhereHas('institution', fn (Builder $i) => $i->where('status', Institution::STATUS_APPROVED)));
    }

    /**
     * The cohort as students see it: free offers that are not open are not offered. A copy to show,
     * never to save.
     */
    public function asSeenByStudents(): static
    {
        if ($this->free_status === null || $this->freeEntryOpen()) {
            return $this;
        }
        $shown = clone $this;
        foreach ($this->freePackages() as $package) {
            $shown->setAttribute(CohortOffers::COLUMNS[$package][0], false);
        }
        $shown->include_library = $shown->sells_library || $shown->sells_bundle;

        return $shown;
    }

    /** The current agreement about the free offers. */
    public function freeAgreement(): HasOne
    {
        return $this->hasOne(CohortFreeAgreement::class, 'cohort_id')
            ->ofMany(['id' => 'max'], fn (Builder $q) => $q->where('status', '!=', CohortFreeAgreement::CLOSED));
    }

    public function freeAgreements(): HasMany
    {
        return $this->hasMany(CohortFreeAgreement::class, 'cohort_id');
    }

    public function joinRequests(): HasMany
    {
        return $this->hasMany(CohortJoinRequest::class, 'cohort_id');
    }

    /** An extra class with a price needs a cohort that sells something. */
    public function assertCanSellExtraSession(string $category): void
    {
        if ($category === ClassroomSession::CATEGORY_EXTRA_PAID && $this->isFree()) {
            throw new AdminActionException('هذا الفوج مجاني، فلا تُباع فيه حصص إضافية. اختر «حصة إضافية مجانية».');
        }
    }

    /**
     * What a student can choose today. Live sessions alone are left out when the bundle gives the
     * library for the same price.
     *
     * @return list<array{package_type: string, name: string, price_dzd: float, sessions_count: int, by_request: bool}>
     */
    public function offers(): array
    {
        $offers = [];
        foreach (self::PACKAGES as $package) {
            $price = $this->priceOf($package);
            if ($price === null || ($package === self::PACKAGE_LIVE_ONLY && $price > 0 && $price === $this->priceOf(self::PACKAGE_FULL_BUNDLE))) {
                continue;
            }
            $offers[] = [
                'package_type' => $package,
                'name' => Order::PRODUCT_LABELS[$package],
                'price_dzd' => $price,
                'sessions_count' => $package === self::PACKAGE_LIBRARY_ONLY ? 0 : $this->sessionsPerCycle(),
                // Nothing to pay: the student sends a request and the teacher answers it.
                'by_request' => $price <= 0,
            ];
        }

        return $offers;
    }

    public function getOffersAttribute(): array
    {
        return $this->offers();
    }

    public function sessionsPerCycle(): int
    {
        return max(1, (int) ($this->included_sessions_count ?? 8));
    }

    /**
     * Price and split of an offer today:
     * - live_only: 15% platform fee on the live price
     * - library_only: 10% platform fee on the library price
     * - full_bundle: 15% of the live part + 10% of the library part. The parts are the prices of the
     *   separate offers; a part that is not sold alone is what remains of the bundle price.
     */
    public function resolvePackagePricing(string $packageType = self::PACKAGE_FULL_BUNDLE): array
    {
        $live = $this->priceOf(self::PACKAGE_LIVE_ONLY);
        $library = $this->priceOf(self::PACKAGE_LIBRARY_ONLY);

        if ($packageType === self::PACKAGE_LIVE_ONLY) {
            return $this->split($packageType, (float) $live, (float) $live, 0.0);
        }
        if ($packageType === self::PACKAGE_LIBRARY_ONLY) {
            return $this->split($packageType, (float) $library, 0.0, (float) $library);
        }

        $gross = $this->priceOf(self::PACKAGE_FULL_BUNDLE) ?? (float) $live + (float) $library;
        if ($live === null && $library === null) {
            $live = $gross;
        }
        $live ??= max(0.0, $gross - $library);
        $library ??= max(0.0, $gross - $live);

        return $this->split(self::PACKAGE_FULL_BUNDLE, $gross, $live, $library);
    }

    /**
     * The split of an amount really paid when it is not today's price: receipts sent before the
     * price was frozen on the order, and prices changed while the student was paying.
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

        return $this->split($pricing['package_type'], $amount, $live, round($amount - $live, 2));
    }

    /** The price before a recent change, when the student was shown that one and may have paid it. */
    public function stillValidOldPrice(string $packageType, float $shownPrice): bool
    {
        $old = $this->previous_offers['prices'][$packageType] ?? null;

        return $old !== null
            && abs($old - $shownPrice) < 1   // the app shows whole dinars
            && now()->lt($this->previous_offers['until'] ?? '1970-01-01');
    }

    private function split(string $packageType, float $gross, float $live, float $library): array
    {
        $liveFee = round($live * self::liveFeeRate(), 2);
        $libraryFee = round($library * self::libraryFeeRate(), 2);
        $platformFee = min($gross, round($liveFee + $libraryFee, 2));

        return [
            'package_type' => $packageType,
            'gross_amount' => round($gross, 2),
            'live_gross_amount' => round($live, 2),
            'library_gross_amount' => round($library, 2),
            'live_platform_fee' => $liveFee,
            'library_platform_fee' => $libraryFee,
            'platform_fee' => $platformFee,
            'teacher_net_amount' => max(0.0, round($gross - $platformFee, 2)),
            'live_access' => $packageType !== self::PACKAGE_LIBRARY_ONLY,
            'library_access' => $packageType !== self::PACKAGE_LIVE_ONLY,
        ];
    }
}
