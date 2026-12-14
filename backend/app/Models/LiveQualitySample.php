<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** One measurement of one participant's connection during a live class. */
class LiveQualitySample extends Model
{
    public const UPDATED_AT = null;

    public const ROLE_TEACHER = 'teacher';

    public const RETENTION_DAYS = 30;

    protected $guarded = ['id'];

    protected $casts = ['metrics' => 'array', 'sampled_at' => 'datetime', 'created_at' => 'datetime'];

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class);
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
