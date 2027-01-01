<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Support\Str;

class Order extends Model
{
    use HasFactory;

    public const STATUS_PENDING = 'pending';
    public const STATUS_COMPLETED = 'completed';
    public const STATUS_FAILED = 'failed';
    public const STATUS_REFUNDED = 'refunded';

    /** Products that are not an offer of a cohort (those are StudyCohort::PACKAGES). */
    public const PRODUCT_EXTRA_SESSION = 'extra_session';
    public const PRODUCT_COURSE = 'course';

    public const PRODUCT_LABELS = [
        StudyCohort::PACKAGE_LIVE_ONLY => 'الحصص المباشرة فقط',
        StudyCohort::PACKAGE_LIBRARY_ONLY => 'المكتبة فقط',
        StudyCohort::PACKAGE_FULL_BUNDLE => 'الباقة الكاملة (الحصص + المكتبة)',
        self::PRODUCT_EXTRA_SESSION => 'حصة إضافية',
        self::PRODUCT_COURSE => 'دورة',
    ];

    /** The teacher an order is for: the one of its cohort, or of its course. */
    public const TEACHER_ID_SQL = 'coalesce('
        . '(select teacher_id from study_cohorts where study_cohorts.id = orders.cohort_id), '
        . '(select teacher_id from courses where courses.id = orders.course_id))';

    protected $fillable = [
        'order_number',
        'user_id',
        'course_id',
        'cohort_id',
        'classroom_session_id',
        'package_type',
        'amount',
        'pricing_snapshot',
        'currency',
        'status',
        'payment_method',
        'gateway_transaction_id',
        'receipt_number',
        'receipt_image_path',
        'receipt_hash',
        'tx_reference',
        'sender_account',
        'sender_ccp',
        'sender_name',
        'paid_amount',
        'transfer_date',
        'destination_account',
        'review_due_at',
        'review_alerted_at',
        'decided_at',
        'verified_amount',
        'credited_days',
        'refunded_amount',
        'rejection_reason',
        'payment_metadata',
        'paid_at',
        'subscription_ends_at',
    ];

    /** Whose bank account paid is for the reviewers only. */
    protected $hidden = ['sender_account', 'sender_ccp', 'sender_name'];

    protected function casts(): array
    {
        return [
            'amount' => 'decimal:2',
            'pricing_snapshot' => 'array',
            'payment_metadata' => 'array',
            'paid_amount' => 'decimal:2',
            'transfer_date' => 'date',
            'review_due_at' => 'datetime',
            'review_alerted_at' => 'datetime',
            'decided_at' => 'datetime',
            'verified_amount' => 'decimal:2',
            'credited_days' => 'integer',
            'refunded_amount' => 'decimal:2',
            'paid_at' => 'datetime',
            'subscription_ends_at' => 'datetime',
        ];
    }

    protected static function boot()
    {
        parent::boot();

        static::creating(function (Order $order) {
            if (empty($order->order_number)) {
                $order->order_number = 'ORD_' . date('Ymd') . '_' . strtoupper(Str::random(6));
            }
            if (empty($order->receipt_number)) {
                $order->receipt_number = 'RCP_' . strtoupper(Str::random(10));
            }
        });
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function course(): BelongsTo
    {
        return $this->belongsTo(Course::class);
    }

    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    /** The extra session this order pays for, if it is one. */
    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class);
    }

    public function productLabel(): string
    {
        return self::PRODUCT_LABELS[$this->package_type] ?? 'اشتراك';
    }

    /** What was bought, by name: the cohort (and the extra session in it), or the course. */
    public function productTitle(): ?string
    {
        $title = $this->cohort?->name ?? $this->course?->title;

        return $this->classroomSession ? "{$this->classroomSession->title}، {$title}" : $title;
    }

    /**
     * This payment was accepted, its subscription ran, and it is over: what is due now is a renewal,
     * not a complaint. Set the `membership` relation first when asking for many orders.
     */
    public function subscriptionIsOver(): bool
    {
        if ($this->status !== self::STATUS_COMPLETED || ! $this->cohort_id || $this->classroom_session_id) {
            return false;
        }
        $member = $this->relationLoaded('membership')
            ? $this->getRelation('membership')
            : CohortMember::where('cohort_id', $this->cohort_id)->where('student_id', $this->user_id)->first();

        return $member !== null && $member->status !== 'cancelled' && $member->hasEnded()
            && ($this->decided_at ?? $this->created_at)->lt($member->ends_at);
    }

    public function taughtBy(): ?User
    {
        return $this->cohort?->teacher ?? $this->course?->teacher;
    }

    /** The language school or academy the cohort or course belongs to, if any. */
    public function institution(): ?Institution
    {
        return $this->cohort?->institution ?? $this->course?->institution;
    }

    /** Receipts that still wait for a decision. */
    public function scopeAwaitingReview(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_PENDING)->whereNotNull('receipt_image_path');
    }

    /** What was really paid, as far as we know: read by the reviewer, else typed by the student. */
    public function receivedAmount(): ?float
    {
        $amount = $this->verified_amount ?? $this->paid_amount;

        return $amount === null ? null : (float) $amount;
    }

    /** How much is missing from a payment; under one dinar is rounding. */
    public function missingFrom(?float $received): float
    {
        $missing = $received === null ? 0.0 : round((float) $this->amount - $received, 2);

        return $missing >= 1 ? $missing : 0.0;
    }

    public function isLate(): bool
    {
        return $this->status === self::STATUS_PENDING && $this->review_due_at?->isPast() === true;
    }

    public function scopeForTeacher(Builder $query, int $teacherId): Builder
    {
        return $query->whereRaw(self::TEACHER_ID_SQL . ' = ?', [$teacherId]);
    }

    /** Complaints of the student about this receipt. */
    public function supportCases(): HasMany
    {
        return $this->hasMany(SupportCase::class);
    }

    public function openCase(): HasOne
    {
        return $this->hasOne(SupportCase::class)->where('status', SupportCase::STATUS_OPEN)->latestOfMany();
    }

    public function earning(): HasOne
    {
        return $this->hasOne(TeacherEarning::class);
    }

    /**
     * Short-lived signed URL to view the payment receipt. Receipts are never linked publicly:
     * direct /storage/receipts/* access is blocked by the web server router.
     */
    public function receiptViewUrl(int $minutes = 30): ?string
    {
        if (empty($this->receipt_image_path)) {
            return null;
        }

        // Expiry snapped to a time bucket so the URL stays identical between dashboard polls
        // (the admin panel refreshes every few seconds; a changing URL would re-download the image).
        $bucket = max(60, $minutes * 60);
        $expiresAt = \Illuminate\Support\Carbon::createFromTimestamp(
            (int) (ceil(time() / $bucket) * $bucket) + $bucket
        );

        return \Illuminate\Support\Facades\URL::temporarySignedRoute(
            'api.v1.media.receipts.view',
            $expiresAt,
            ['orderId' => $this->id]
        );
    }
}
