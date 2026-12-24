<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;

/** One of our LiveKit servers. Live classes are spread over them automatically. */
class MediaServer extends Model
{
    public const STATUS_WORKING = 'working';
    public const STATUS_FAILING = 'failing';   // did not answer, not yet given up on
    public const STATUS_DOWN = 'down';
    public const STATUS_DISABLED = 'disabled'; // takes no new class; the running ones finish on it

    protected $fillable = ['name', 'url', 'api_key', 'api_secret', 'capacity', 'is_enabled', 'supports_recording'];

    protected $hidden = ['api_secret'];

    protected function casts(): array
    {
        return [
            'api_secret' => 'encrypted',
            'capacity' => 'integer',
            'is_enabled' => 'boolean',
            'supports_recording' => 'boolean',
            'failures' => 'integer',
            'failing_since' => 'datetime',
            'checked_at' => 'datetime',
            'rooms_count' => 'integer',
            'participants_count' => 'integer',
        ];
    }

    public function sessions(): HasMany
    {
        return $this->hasMany(ClassroomSession::class);
    }

    /** Classes holding places on this server now. */
    public function runningSessions(): HasMany
    {
        return $this->sessions()->where('media_seats', '>', 0);
    }

    public function isFailing(): bool
    {
        return $this->failing_since !== null;
    }

    /**
     * Given up on: several checks failed, over long enough that the apps stopped trying to repair
     * their own connection to it. Moving a class earlier could split it over two servers.
     */
    public function isDown(): bool
    {
        return $this->failing_since !== null
            && $this->failures >= (int) config('streaming.servers.down_after_failures')
            && $this->failing_since->lte(now()->subSeconds((int) config('streaming.servers.down_after_seconds')));
    }

    public function status(): string
    {
        return match (true) {
            $this->isDown() => self::STATUS_DOWN,
            $this->isFailing() => self::STATUS_FAILING,
            ! $this->is_enabled => self::STATUS_DISABLED,
            default => self::STATUS_WORKING,
        };
    }

    /** Servers that may receive a new class. */
    public function scopeAvailable(Builder $query): Builder
    {
        return $query->where('is_enabled', true)->whereNull('failing_since');
    }
}
