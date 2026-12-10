<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A 15-minute, view-only look at a user's account by support staff. */
class ImpersonationSession extends Model
{
    public const DURATION_MINUTES = 15;

    protected $fillable = ['admin_id', 'user_id', 'reason', 'code_hash', 'token_id', 'expires_at', 'exchanged_at', 'ended_at'];

    protected $casts = [
        'expires_at' => 'datetime',
        'exchanged_at' => 'datetime',
        'ended_at' => 'datetime',
    ];

    public function admin(): BelongsTo
    {
        return $this->belongsTo(User::class, 'admin_id');
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function isActive(): bool
    {
        return $this->ended_at === null && $this->expires_at->isFuture();
    }
}
