<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class LiveAlert extends Model
{
    public const NOT_STARTED = 'not_started';
    public const TEACHER_DROPPED = 'teacher_dropped';
    public const LOW_ATTENDANCE = 'low_attendance';
    public const RECORDING_FAILED = 'recording_failed';
    public const SHARED_ACCOUNT = 'shared_account';

    public const SERVER_DOWN = 'server_down';
    public const SERVERS_FULL = 'servers_full';
    public const SERVERS_NEAR_FULL = 'servers_near_full';

    /** The uploads volume is filling up. */
    public const STORAGE_LOW = 'storage_low';

    /** A problem that lasts is not shown again right after someone closed its alert. */
    private const QUIET_MINUTES = 60;

    public const LABELS = [
        self::NOT_STARTED => 'حصة لم تبدأ',
        self::TEACHER_DROPPED => 'الأستاذ انقطع',
        self::LOW_ATTENDANCE => 'حضور ضعيف',
        self::RECORDING_FAILED => 'فشل التسجيل',
        self::SHARED_ACCOUNT => 'حساب مشبوه (مشاركة حساب)',
        self::SERVER_DOWN => 'خادم بث متوقف',
        self::SERVERS_FULL => 'خوادم البث ممتلئة',
        self::SERVERS_NEAR_FULL => 'خوادم البث قاربت الامتلاء',
        self::STORAGE_LOW => 'مساحة التخزين تمتلئ',
    ];

    protected $guarded = ['id'];

    protected $casts = ['data' => 'array', 'resolved_at' => 'datetime'];

    public function classroomSession(): BelongsTo
    {
        return $this->belongsTo(ClassroomSession::class);
    }

    /** Opens the alert, again when it was resolved and the problem is back. */
    public static function reopen(string $type, string $severity, string $dedupe, string $message, array $data = [], ?ClassroomSession $session = null): self
    {
        $values = [
            'classroom_session_id' => $session?->id,
            'type' => $type,
            'severity' => $severity,
            'message' => $message,
            'data' => $data,
            'resolved_at' => null,
            'resolved_by' => null,
        ];
        $alert = self::createOrFirst(['dedupe_key' => $dedupe], $values);
        $closedByHand = $alert->resolved_by !== null && $alert->resolved_at?->gt(now()->subMinutes(self::QUIET_MINUTES));
        if (! $alert->wasRecentlyCreated && $alert->resolved_at !== null && ! $closedByHand) {
            $alert->update($values);
        }

        return $alert;
    }

    public function scopeOpen(Builder $query): Builder
    {
        return $query->whereNull('resolved_at');
    }
}
