<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A LiveKit webhook event, kept for the Live Ops center and for alerts. */
class LiveEvent extends Model
{
    public const UPDATED_AT = null;

    protected $guarded = ['id'];

    protected $casts = ['payload' => 'array', 'occurred_at' => 'datetime'];

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class);
    }
}
