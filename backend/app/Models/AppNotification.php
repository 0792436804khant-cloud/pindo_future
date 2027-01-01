<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use App\Jobs\SendPushNotificationJob;
use Illuminate\Support\Carbon;

class AppNotification extends Model
{
    use HasFactory;

    public const TYPE_LIVE_SESSION_STARTED = 'live_session_started';
    public const TYPE_LIVE_SESSION_STARTING = 'live_session_starting';
    public const TYPE_PAYMENT_CONFIRMED = 'payment_confirmed';
    public const TYPE_COURSE_ENROLLED = 'course_enrolled';
    public const TYPE_RECORDING_READY = 'recording_ready';
    public const TYPE_GUARDIAN_ALERT = 'guardian_alert';
    public const TYPE_TEACHER_VERIFIED = 'teacher_verified';
    public const TYPE_TEACHER_NEW_COHORT = 'teacher_new_cohort';
    public const TYPE_SUBSCRIPTION_LOW = 'subscription_sessions_low';
    public const TYPE_SUBSCRIPTION_QUOTA_REACHED = 'subscription_quota_reached';
    public const TYPE_SUBSCRIPTION_SESSIONS_USED = 'subscription_sessions_used';
    public const TYPE_SUBSCRIPTION_ENDING = 'subscription_ending';
    public const TYPE_SUBSCRIPTION_ENDED = 'subscription_ended';
    public const TYPE_SUBSCRIPTION_LIBRARY_ENDED = 'subscription_library_ended';
    public const TYPE_SESSION = 'session';
    public const TYPE_SESSION_CANCELLED = 'session_cancelled';
    public const TYPE_SESSION_RESCHEDULED = 'session_rescheduled';

    /** Types whose meaning expires with the session they point to (reminders, "live now", schedule notices). */
    public const SESSION_BOUND_TYPES = [
        self::TYPE_LIVE_SESSION_STARTED,
        self::TYPE_LIVE_SESSION_STARTING,
        self::TYPE_SESSION,
        self::TYPE_SESSION_RESCHEDULED,
        self::TYPE_GUARDIAN_ALERT,
    ];

    /**
     * Every notification created through Eloquent is pushed to the recipient's devices.
     * Bulk inserts go through NotificationService::insertMany(), which pushes explicitly.
     */
    protected static function booted(): void
    {
        static::created(function (AppNotification $notification) {
            SendPushNotificationJob::dispatchIfEnabled(
                [(int) $notification->user_id],
                (string) $notification->title,
                (string) $notification->body,
                (string) $notification->type,
                array_merge(is_array($notification->data) ? $notification->data : [], ['notification_id' => $notification->id]),
            );
        });
    }

    /**
     * Android channel (sound/priority) for a notification: live alerts ring loudly,
     * session reminders and schedule changes use the sessions channel, the rest is quiet.
     */
    public static function channelFor(string $type, array $data = []): string
    {
        if ($type === self::TYPE_LIVE_SESSION_STARTED || ! empty($data['is_live'])) {
            return 'live';
        }
        if (in_array($type, [self::TYPE_LIVE_SESSION_STARTING, self::TYPE_SESSION, self::TYPE_SESSION_CANCELLED, self::TYPE_SESSION_RESCHEDULED, 'reminder'], true)
            || ! empty($data['reminder_window'])
            || ($data['action'] ?? null) === 'renew') {
            return 'sessions';
        }

        return 'general';
    }

    /**
     * Single API shape used by the notification center and the dashboards (Arabic relative time).
     */
    public function toApiArray(): array
    {
        $data = is_array($this->data) ? $this->data : [];
        $created = $this->created_at ?? Carbon::now();

        return [
            'id' => $this->id,
            'type' => $this->type,
            'channel' => self::channelFor((string) $this->type, $data),
            'title' => $this->title,
            'body' => $this->body,
            'data' => (object) $data,
            'session_id' => $data['session_id'] ?? null,
            'is_read' => $this->read_at !== null,
            'read_at' => $this->read_at?->toIso8601String(),
            'created_at' => $created->toIso8601String(),
            'time_ago' => $created->copy()->locale('ar')->diffForHumans(),
        ];
    }

    protected $fillable = [
        'user_id',
        'type',
        'title',
        'body',
        'data',
        'read_at',
    ];

    protected function casts(): array
    {
        return [
            'data' => 'array',
            'read_at' => 'datetime',
        ];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public function scopeUnread(Builder $query): Builder
    {
        return $query->whereNull('read_at');
    }

    public function scopeForSession(Builder $query, string $sessionId): Builder
    {
        return $query->where('data->session_id', $sessionId);
    }

    public function scopeForUser(Builder $query, int $userId): Builder
    {
        return $query->where('user_id', $userId);
    }

    public function markAsRead(): bool
    {
        if (is_null($this->read_at)) {
            return $this->update(['read_at' => now()]);
        }
        return true;
    }
}
