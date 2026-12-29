<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

/** A complaint about one payment receipt, or a question to the support team (without an order). */
class SupportCase extends Model
{
    public const STATUS_OPEN = 'open';
    public const STATUS_CLOSED = 'closed';

    public const WAITING_STAFF = 'staff';
    public const WAITING_USER = 'user';

    public const DECISION_APPROVED = 'approved';
    public const DECISION_REFUNDED = 'refunded';
    public const DECISION_COMPENSATED = 'compensated';
    public const DECISION_SOLVED = 'solved';
    public const DECISION_DISMISSED = 'dismissed';
    public const DECISION_WITHDRAWN = 'withdrawn';

    public const DECISIONS = [
        self::DECISION_APPROVED => 'قُبل الوصل',
        self::DECISION_REFUNDED => 'أُرجع المال',
        self::DECISION_COMPENSATED => 'أُضيف تعويض',
        self::DECISION_SOLVED => 'حُلّت',
        self::DECISION_DISMISSED => 'رُفضت',
        self::DECISION_WITHDRAWN => 'أغلقها صاحبها',
    ];

    /** Reasons of a complaint about a receipt. */
    public const RECEIPT_REASONS = [
        'rejected_wrongly' => 'رُفض وصلي وأنا دفعت',
        'late_review' => 'تأخر الرد على وصلي',
        'not_activated' => 'قُبل الوصل ولم يُفتح الاشتراك',
        'refund' => 'أريد استرجاع مالي',
        'receipt_other' => 'مشكلة أخرى في هذا الدفع',
    ];

    /** Subjects of a question to the support team. */
    public const SUPPORT_REASONS = [
        'live' => 'الحصة المباشرة',
        'payment' => 'الدفع والاشتراك',
        'recording' => 'التسجيلات والمكتبة',
        'credits' => 'رصيد الحصص أو الحضور',
        'sound' => 'الصوت أو السبورة',
        'payout' => 'المستحقات والسحب',
        'cohorts' => 'الأفواج والباقات',
        'suggestion' => 'اقتراح',
        'other' => 'أخرى',
    ];

    /** A conversation the administration started. One stays open per person, like a chat. */
    public const FROM_ADMIN = 'admin_message';

    protected $fillable = [
        'user_id', 'order_id', 'category', 'status', 'waiting_on', 'waiting_since', 'decision', 'decision_note',
        'refund_amount', 'refund_reference', 'added_days', 'added_sessions', 'resolved_by', 'resolved_at',
    ];

    protected $attributes = ['status' => self::STATUS_OPEN, 'waiting_on' => self::WAITING_STAFF];

    protected function casts(): array
    {
        return [
            'waiting_since' => 'datetime',
            'resolved_at' => 'datetime',
            'refund_amount' => 'decimal:2',
            'added_days' => 'integer',
            'added_sessions' => 'integer',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function order(): BelongsTo
    {
        return $this->belongsTo(Order::class);
    }

    public function resolver(): BelongsTo
    {
        return $this->belongsTo(User::class, 'resolved_by');
    }

    public function messages(): HasMany
    {
        return $this->hasMany(CaseMessage::class)->orderBy('id');
    }

    public function scopeOpen(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_OPEN);
    }

    public function scopeWaitingForStaff(Builder $query): Builder
    {
        return $query->open()->where('waiting_on', self::WAITING_STAFF);
    }

    public function isOpen(): bool
    {
        return $this->status === self::STATUS_OPEN;
    }

    public function reasonLabel(): string
    {
        return self::RECEIPT_REASONS[$this->category] ?? self::SUPPORT_REASONS[$this->category]
            ?? ($this->category === self::FROM_ADMIN ? 'رسالة من الإدارة' : $this->category);
    }
}
