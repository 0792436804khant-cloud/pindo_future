<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** How full a media server got on one day; scope "all" is every class together. */
class MediaServerDailyStat extends Model
{
    public const SCOPE_ALL = 'all';

    protected $guarded = ['id'];

    protected function casts(): array
    {
        return [
            'capacity' => 'integer',
            'peak_seats' => 'integer',
            'peak_participants' => 'integer',
            'classes_count' => 'integer',
            'down_minutes' => 'integer',
        ];
    }

    public function mediaServer(): BelongsTo
    {
        return $this->belongsTo(MediaServer::class);
    }
}
