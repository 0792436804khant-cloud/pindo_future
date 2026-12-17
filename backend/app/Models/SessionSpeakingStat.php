<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** Seconds a student was heard in a live session (speaking mode). */
class SessionSpeakingStat extends Model
{
    protected $fillable = [
        'classroom_session_id',
        'student_id',
        'spoken_seconds',
        'last_reported_at',
    ];

    protected function casts(): array
    {
        return [
            'spoken_seconds' => 'integer',
            'last_reported_at' => 'datetime',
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
}
