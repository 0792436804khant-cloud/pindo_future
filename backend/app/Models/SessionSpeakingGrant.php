<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * A student allowed to speak (publish their microphone) in a live session. Active while
 * revoked_at is empty.
 */
class SessionSpeakingGrant extends Model
{
    public const REASON_TEACHER = 'teacher';
    public const REASON_CLOSE_ALL = 'close_all';
    public const REASON_MODE_DISABLED = 'mode_disabled';
    public const REASON_SESSION_ENDED = 'session_ended';

    protected $fillable = [
        'classroom_session_id',
        'student_id',
        'granted_by',
        'granted_at',
        'revoked_at',
        'revoked_by',
        'reason',
    ];

    protected function casts(): array
    {
        return [
            'granted_at' => 'datetime',
            'revoked_at' => 'datetime',
        ];
    }

    public function session(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class, 'classroom_session_id');
    }

    public function student(): BelongsTo
    {
        return $this->belongsTo(User::class, 'student_id');
    }

    public function grantor(): BelongsTo
    {
        return $this->belongsTo(User::class, 'granted_by');
    }

    public function scopeActive(Builder $query): Builder
    {
        return $query->whereNull('revoked_at');
    }
}
