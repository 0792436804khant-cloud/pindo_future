<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class LiveAlert extends Model
{
    public const NOT_STARTED = 'not_started';
    public const TEACHER_DROPPED = 'teacher_dropped';
    public const LOW_ATTENDANCE = 'low_attendance';
    public const RECORDING_FAILED = 'recording_failed';
    public const SHARED_ACCOUNT = 'shared_account';

    public const LABELS = [
        self::NOT_STARTED => 'حصة لم تبدأ',
        self::TEACHER_DROPPED => 'الأستاذ انقطع',
        self::LOW_ATTENDANCE => 'حضور ضعيف',
        self::RECORDING_FAILED => 'فشل التسجيل',
        self::SHARED_ACCOUNT => 'حساب مشبوه (مشاركة حساب)',
    ];

    protected $guarded = ['id'];

    protected $casts = ['data' => 'array', 'resolved_at' => 'datetime'];

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class);
    }

    public function scopeOpen(Builder $query): Builder
    {
        return $query->whereNull('resolved_at');
    }
}
