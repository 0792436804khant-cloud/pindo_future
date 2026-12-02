<?php

namespace App\Models;

use Carbon\Carbon;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Str;

class ClassroomSession extends Model
{
    use HasFactory;

    public const STATUS_SCHEDULED = 'scheduled';
    public const STATUS_ACTIVE = 'active';
    public const STATUS_ENDED = 'ended';
    public const STATUS_CANCELLED = 'cancelled';

    public const CATEGORY_REGULAR = 'regular';
    public const CATEGORY_EXTRA_FREE = 'extra_free';
    public const CATEGORY_EXTRA_PAID = 'extra_paid';

    public const EARLY_JOIN_LEAD_MINUTES = 15;
    public const GRACE_END_MINUTES = 30;

    public const ALL_STATUSES = [
        self::STATUS_SCHEDULED,
        self::STATUS_ACTIVE,
        self::STATUS_ENDED,
        self::STATUS_CANCELLED,
    ];

    protected $fillable = [
        'session_id',
        'user_id',
        'cohort_id',
        'session_number',
        'session_category',
        'extra_price_dzd',
        'title',
        'description',
        'status',
        'max_participants',
        'settings',
        'scheduled_at',
        'started_at',
        'ended_at',
    ];

    protected function casts(): array
    {
        return [
            'settings' => 'array',
            'max_participants' => 'integer',
            'session_number' => 'integer',
            'extra_price_dzd' => 'float',
            'scheduled_at' => 'datetime',
            'started_at' => 'datetime',
            'ended_at' => 'datetime',
        ];
    }

    /**
     * Auto-generate unique Session ID upon creation if not provided.
     */
    protected static function boot()
    {
        parent::boot();

        static::creating(function (ClassroomSession $session) {
            if (empty($session->session_id)) {
                $session->session_id = self::generateUniqueSessionId();
            }
        });
    }

    /**
     * Generate collision-free Session ID formatted as SES_XXXXXXXX.
     */
    public static function generateUniqueSessionId(): string
    {
        do {
            $candidate = 'SES_' . strtoupper(Str::random(8));
        } while (self::where('session_id', $candidate)->exists());

        return $candidate;
    }

    /**
     * Teacher / Host relationship.
     */
    public function teacher(): BelongsTo
    {
        return $this->belongsTo(User::class, 'user_id');
    }

    /**
     * Study cohort relationship.
     */
    public function cohort(): BelongsTo
    {
        return $this->belongsTo(StudyCohort::class, 'cohort_id');
    }

    public function messages(): HasMany
    {
        return $this->hasMany(ClassroomMessage::class, 'session_id', 'session_id');
    }

    public function attendances(): HasMany
    {
        return $this->hasMany(ClassroomAttendance::class, 'session_id', 'session_id');
    }

    public function recordings(): HasMany
    {
        return $this->hasMany(SessionRecording::class, 'classroom_session_id');
    }

    /**
     * Associated course curriculum lesson (if session is part of a course).
     */
    public function lesson(): \Illuminate\Database\Eloquent\Relations\HasOne
    {
        return $this->hasOne(CourseLesson::class, 'classroom_session_id');
    }

    /**
     * Transition session to active state.
     */
    public function start(): void
    {
        $this->update([
            'status' => self::STATUS_ACTIVE,
            'started_at' => now(),
        ]);
    }

    /**
     * Transition session to ended state.
     */
    public function end(): void
    {
        $this->update([
            'status' => self::STATUS_ENDED,
            'ended_at' => now(),
        ]);
    }

    public function isActive(): bool
    {
        return $this->status === self::STATUS_ACTIVE;
    }

    public function isScheduled(): bool
    {
        return $this->status === self::STATUS_SCHEDULED;
    }

    public function isEnded(): bool
    {
        return $this->status === self::STATUS_ENDED;
    }

    /**
     * Resolve configured duration in minutes for this session (defaults to 120 min).
     */
    public function getDurationMinutes(): int
    {
        $configured = (int) ($this->settings['duration_minutes'] ?? 120);

        return $configured > 0 ? $configured : 120;
    }

    /**
     * Compute whether the session is currently inside its scheduled broadcast time window.
     * Allows a 15-minute pre-start buffer and 30-minute wrap-up grace period.
     */
    public function getBroadcastWindow(?Carbon $referenceNow = null): array
    {
        if (! $this->scheduled_at) {
            return [
                'has_schedule' => false,
                'state' => 'open',
                'scheduled_at' => null,
                'opens_at' => null,
                'closes_at' => null,
            ];
        }

        $now = $referenceNow ?? now();
        $scheduledAt = Carbon::parse($this->scheduled_at);
        $opensAt = $scheduledAt->copy()->subMinutes(self::EARLY_JOIN_LEAD_MINUTES);
        $closesAt = $scheduledAt->copy()->addMinutes($this->getDurationMinutes() + self::GRACE_END_MINUTES);

        if ($now->lt($opensAt)) {
            $state = 'too_early';
        } elseif ($now->gt($closesAt)) {
            $state = 'expired';
        } else {
            $state = 'open';
        }

        return [
            'has_schedule' => true,
            'state' => $state,
            'scheduled_at' => $scheduledAt,
            'opens_at' => $opensAt,
            'closes_at' => $closesAt,
        ];
    }

    public function isWithinBroadcastWindow(?Carbon $referenceNow = null): bool
    {
        return $this->getBroadcastWindow($referenceNow)['state'] === 'open';
    }

    public function isEffectivelyLive(?Carbon $referenceNow = null): bool
    {
        return $this->isActive() && $this->isWithinBroadcastWindow($referenceNow);
    }

    /**
     * Determine if a classroom session has permanently finished or missed its broadcast window.
     */
    public function isExpired(?Carbon $referenceNow = null): bool
    {
        if (in_array($this->status, [self::STATUS_ENDED, self::STATUS_CANCELLED], true)) {
            return true;
        }

        if (! $this->scheduled_at) {
            return false;
        }

        return $this->getBroadcastWindow($referenceNow)['state'] === 'expired';
    }

    /**
     * True while a scheduled/active session can still start, is live, or will occur in the future.
     */
    public function isStillUpcomingOrLive(?Carbon $referenceNow = null): bool
    {
        return ! $this->isExpired($referenceNow);
    }

    /**
     * Self-heal stale active sessions:
     * - Future scheduled sessions accidentally marked active reset to scheduled.
     * - Past active sessions whose broadcast window has already closed transition to ended.
     */
    public function normalizePrematureActiveState(?Carbon $referenceNow = null): bool
    {
        if ($this->status !== self::STATUS_ACTIVE || ! $this->scheduled_at) {
            return false;
        }

        $window = $this->getBroadcastWindow($referenceNow);
        if ($window['state'] === 'too_early') {
            $this->update([
                'status' => self::STATUS_SCHEDULED,
                'started_at' => null,
            ]);

            return true;
        }

        if ($window['state'] === 'expired') {
            $this->update([
                'status' => self::STATUS_ENDED,
                'ended_at' => $window['closes_at'] ?? ($referenceNow ?? now()),
            ]);

            return true;
        }

        return false;
    }

    /**
     * Scopes.
     */
    public function scopeActive(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_ACTIVE);
    }

    public function scopeUpcoming(Builder $query): Builder
    {
        return $query->where('status', self::STATUS_SCHEDULED);
    }

    public function scopeBySessionId(Builder $query, string $sessionId): Builder
    {
        return $query->where('session_id', $sessionId);
    }
}
