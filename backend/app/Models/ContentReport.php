<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;

class ContentReport extends Model
{
    use HasFactory;

    public const STATUS_NEW = 'pending';
    public const STATUS_IN_PROGRESS = 'in_progress';
    public const STATUS_RESOLVED = 'resolved';
    public const STATUS_DISMISSED = 'dismissed';

    public const REASONS = [
        'harassment' => 'تنمر أو مضايقة',
        'inappropriate_content' => 'محتوى غير لائق',
        'hate_speech' => 'كلام كراهية أو عنصرية',
        'spam' => 'إزعاج أو احتيال',
        'other' => 'سبب آخر',
    ];

    protected $fillable = [
        'reporter_id',
        'reported_user_id',
        'classroom_session_id',
        'classroom_message_id',
        'cohort_chat_message_id',
        'reported_text',
        'reason',
        'details',
        'status',
        'resolved_by',
        'resolved_at',
        'resolution_note',
    ];

    protected $casts = [
        'resolved_at' => 'datetime',
    ];

    public function reporter(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reporter_id');
    }

    public function reportedUser(): BelongsTo
    {
        return $this->belongsTo(User::class, 'reported_user_id');
    }

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class, 'classroom_session_id');
    }

    public function classroomMessage(): BelongsTo
    {
        return $this->belongsTo(ClassroomMessage::class, 'classroom_message_id');
    }

    public function cohortChatMessage(): BelongsTo
    {
        return $this->belongsTo(CohortChatMessage::class);
    }

    /** The conversation between the reporter and the administration. */
    public function messages(): HasMany
    {
        return $this->hasMany(CaseMessage::class)->orderBy('id');
    }

    public function scopeOpen(Builder $query): Builder
    {
        return $query->whereIn('status', [self::STATUS_NEW, self::STATUS_IN_PROGRESS]);
    }

    public function isOpen(): bool
    {
        return in_array($this->status, [self::STATUS_NEW, self::STATUS_IN_PROGRESS], true);
    }

    public function reasonLabel(): string
    {
        return self::REASONS[$this->reason] ?? $this->reason;
    }

    public function resolver(): BelongsTo
    {
        return $this->belongsTo(User::class, 'resolved_by');
    }
}
