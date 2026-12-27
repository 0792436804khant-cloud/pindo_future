<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** What the administration and the owner of a cohort agreed on about its free offers. */
class CohortFreeAgreement extends Model
{
    public const PENDING = 'pending';     // waits for the administration
    public const TERMS = 'terms';         // the administration asks for something: waits for the owner
    public const APPROVED = 'approved';
    public const REJECTED = 'rejected';
    public const CLOSED = 'closed';       // replaced by a newer one, or nothing is free any more

    public const LABELS = [
        self::PENDING => 'ينتظر موافقة الإدارة',
        self::TERMS => 'شروط تنتظر قبول صاحب الفوج',
        self::APPROVED => 'متفق عليه ومفتوح',
        self::REJECTED => 'مرفوض',
        self::CLOSED => 'منتهٍ',
    ];

    protected $fillable = [
        'cohort_id', 'requested_by', 'status', 'packages', 'owner_note', 'terms', 'max_students', 'until',
        'review_note', 'reviewed_by', 'reviewed_at', 'accepted_by', 'accepted_at',
    ];

    protected $casts = [
        'packages' => 'array',
        'max_students' => 'integer',
        'until' => 'date',
        'reviewed_at' => 'datetime',
        'accepted_at' => 'datetime',
    ];

    public function scopeCurrent(Builder $query): Builder
    {
        return $query->where('status', '!=', self::CLOSED);
    }

    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    public function requester(): BelongsTo
    {
        return $this->belongsTo(User::class, 'requested_by');
    }

    public function reviewer(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reviewed_by');
    }

    public function accepter(): BelongsTo
    {
        return $this->belongsTo(User::class, 'accepted_by');
    }

    /** The conditions in one readable line; null when there are none. */
    public function conditions(): ?string
    {
        return collect([
            $this->terms,
            $this->max_students ? "أقصى عدد للتلاميذ: {$this->max_students}" : null,
            $this->until ? "مجاني إلى غاية {$this->until->format('Y-m-d')}" : null,
        ])->filter()->implode(' • ') ?: null;
    }
}
