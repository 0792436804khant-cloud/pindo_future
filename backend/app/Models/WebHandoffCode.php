<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A one-time code that signs a mobile user into the web app. */
class WebHandoffCode extends Model
{
    protected $fillable = ['user_id', 'code_hash', 'intent', 'expires_at', 'used_at'];

    protected $casts = [
        'intent' => 'array',
        'expires_at' => 'datetime',
        'used_at' => 'datetime',
    ];

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }
}
