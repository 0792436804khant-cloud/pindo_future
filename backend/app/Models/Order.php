<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasOne;
use Illuminate\Support\Str;

class Order extends Model
{
    use HasFactory;

    public const STATUS_PENDING = 'pending';
    public const STATUS_COMPLETED = 'completed';
    public const STATUS_FAILED = 'failed';
    public const STATUS_REFUNDED = 'refunded';

    /** The teacher an order is for: the one of its cohort, or of its course. */
    public const TEACHER_ID_SQL = 'coalesce('
        . '(select teacher_id from study_cohorts where study_cohorts.id = orders.cohort_id), '
        . '(select teacher_id from courses where courses.id = orders.course_id))';

    protected $fillable = [
        'order_number',
        'user_id',
        'course_id',
        'cohort_id',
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
        'rejection_reason',
        'payment_metadata',
        'paid_at',
        'subscription_ends_at',
    ];

    protected function casts(): array
    {
        return [
            'amount' => 'decimal:2',
            'pricing_snapshot' => 'array',
            'payment_metadata' => 'array',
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

    public function taughtBy(): ?User
    {
        return $this->cohort?->teacher ?? $this->course?->teacher;
    }

    /** The language school or academy the cohort or course belongs to, if any. */
    public function institution(): ?Institution
    {
        return $this->cohort?->institution ?? $this->course?->institution;
    }

    public function scopeForTeacher(Builder $query, int $teacherId): Builder
    {
        return $query->whereRaw(self::TEACHER_ID_SQL . ' = ?', [$teacherId]);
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
