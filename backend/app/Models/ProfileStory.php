<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/** A 24-hour story of a teacher or of an institution (institution_id set). */
class ProfileStory extends Model
{
    public const TYPE_TEXT = 'text';
    public const TYPE_IMAGE = 'image';
    public const TYPE_VIDEO = 'video';
    public const TYPE_FILE = 'file';

    public const TYPES = [self::TYPE_TEXT, self::TYPE_IMAGE, self::TYPE_VIDEO, self::TYPE_FILE];

    /** How long a story stays visible. */
    public const LIFETIME_HOURS = 24;

    protected $fillable = [
        'user_id', 'institution_id', 'media_type', 'text', 'media_path', 'media_mime', 'file_name',
        'file_size', 'tag', 'link_url', 'link_title', 'is_live_alert', 'views_count', 'expires_at',
    ];

    protected function casts(): array
    {
        return [
            'is_live_alert' => 'boolean',
            'views_count' => 'integer',
            'file_size' => 'integer',
            'expires_at' => 'datetime',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function institution(): BelongsTo
    {
        return $this->belongsTo(Institution::class);
    }

    public function scopeActive(Builder $query): Builder
    {
        return $query->where('expires_at', '>', now());
    }
}
