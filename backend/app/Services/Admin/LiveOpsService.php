<?php

namespace App\Services\Admin;

use App\Jobs\StartServerRecordingJob;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\LiveAlert;
use App\Models\LiveEvent;
use App\Models\User;
use App\Services\Streaming\LiveKitRoomService;
use App\Services\Streaming\LiveKitTokenService;
use App\Services\Streaming\LiveAttendanceService;
use App\Services\Streaming\ServerRecordingService;
use App\Services\Streaming\SpeakingModeService;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\Log;
use InvalidArgumentException;
use Throwable;

/**
 * Live Ops center: records LiveKit webhooks, keeps live counters on classroom sessions, raises
 * alerts, and carries out the staff actions on a live class (terminate, remove, mute, message).
 */
class LiveOpsService
{
    public const ADMIN_MESSAGE_TOPIC = 'admin_message';

    public function __construct(
        private readonly LiveKitTokenService $tokens,
        private readonly LiveKitRoomService $rooms,
        private readonly AuditLogger $audit,
        private readonly PlatformSettings $settings,
        private readonly LiveAttendanceService $attendance,
        private readonly ServerRecordingService $recordings,
        private readonly SpeakingModeService $speaking,
    ) {}

    /* ------------------------------------------------------------------ webhooks */

    /**
     * Checks a LiveKit webhook: the Authorization header is a JWT signed with our API secret whose
     * `sha256` claim is the base64 SHA-256 of the raw body.
     *
     * @return array<string, mixed> the decoded event
     */
    public function verifyWebhook(string $body, ?string $authorization): array
    {
        $token = trim((string) preg_replace('/^Bearer\s+/i', '', (string) $authorization));
        if ($token === '') {
            throw new InvalidArgumentException('Missing webhook signature.');
        }
        $claims = $this->tokens->forWebhook($token)->validateToken($token);
        $expected = base64_encode(hash('sha256', $body, true));
        if (! isset($claims['sha256']) || ! hash_equals($expected, (string) $claims['sha256'])) {
            throw new InvalidArgumentException('Webhook body checksum mismatch.');
        }
        $event = json_decode($body, true);
        if (! is_array($event) || empty($event['event'])) {
            throw new InvalidArgumentException('Invalid webhook payload.');
        }

        return $event;
    }

    /** The API key of the server that signed a webhook already checked by verifyWebhook(). */
    public function webhookApiKey(?string $authorization): string
    {
        return $this->tokens->forWebhook(trim((string) preg_replace('/^Bearer\s+/i', '', (string) $authorization)))->getApiKey();
    }

    /**
     * Stores one webhook event and updates the session it belongs to. Idempotent on retries.
     *
     * @param  string|null  $apiKey  The server that sent it. A server the class has left still tells
     *                               who left it, but no longer says how the class is going.
     */
    public function recordEvent(array $event, ?string $apiKey = null): ?LiveEvent
    {
        $eventId = $event['id'] ?? null;
        if ($eventId && LiveEvent::where('event_id', $eventId)->exists()) {
            return null;
        }

        $roomName = (string) ($event['room']['name'] ?? $event['egressInfo']['roomName'] ?? '');
        $session = $roomName !== '' ? ClassroomSession::where('session_id', $roomName)->first() : null;
        $participant = $event['participant'] ?? [];
        $fromItsServer = ! $session || $apiKey === null || $apiKey === $this->tokens->forSession($session)->getApiKey();
        if (! $fromItsServer && $event['event'] === 'room_finished') {
            return null; // The room the class left is closed; the class goes on elsewhere.
        }
        $occurredAt = isset($event['createdAt']) && is_numeric($event['createdAt'])
            ? Carbon::createFromTimestamp((int) $event['createdAt'])
            : now();

        // The same webhook delivered twice at the same moment passes the check above.
        $stored = LiveEvent::createOrFirst(['event_id' => $eventId], [
            'classroom_session_id' => $session?->id,
            'room' => $roomName !== '' ? $roomName : '-',
            'event' => (string) $event['event'],
            'participant_identity' => $participant['identity'] ?? null,
            'participant_sid' => $participant['sid'] ?? null,
            'payload' => $this->slimPayload($event),
            'occurred_at' => $occurredAt,
        ]);
        if (! $stored->wasRecentlyCreated) {
            return null;
        }

        if ($session) {
            if ($fromItsServer) {
                $this->applyToSession($session, (string) $event['event'], $event, $occurredAt);
            }
            match ($event['event']) {
                'participant_joined', 'participant_left' => $this->attendance->refresh($session, (string) ($participant['identity'] ?? '')),
                'room_finished' => $this->attendance->closeAll($session),
                'egress_started', 'egress_updated', 'egress_ended' => $this->recordings->handleEgressEvent((string) $event['event'], (array) ($event['egressInfo'] ?? [])),
                default => null,
            };
        }

        return $stored;
    }

    private function applyToSession(ClassroomSession $session, string $type, array $event, Carbon $at): void
    {
        $identity = (string) ($event['participant']['identity'] ?? '');
        $isTeacher = $identity === "teacher_{$session->user_id}";

        switch ($type) {
            case 'room_started':
                $session->forceFill(['room_started_at' => $session->room_started_at ?? $at])->save();
                break;

            case 'room_finished':
                // The places are free again; a class that comes back takes them on the same server.
                $session->forceFill(['live_participants_count' => 0, 'media_seats' => 0])->save();
                $this->speaking->closeForEndedSession($session);
                break;

            case 'participant_joined':
                $count = (int) ($event['room']['numParticipants'] ?? ($session->live_participants_count + 1));
                $session->forceFill([
                    'live_participants_count' => $count,
                    'peak_participants_count' => max($count, (int) $session->peak_participants_count),
                ] + ($isTeacher ? ['teacher_connected_at' => $at, 'teacher_disconnected_at' => null] : []))->save();
                // Speaking mode: a reconnecting student gets back the microphone the teacher opened
                // (their token is always listen-only).
                if (! $isTeacher) {
                    $this->speaking->reapply($session, $identity);
                }
                if ($isTeacher) {
                    $this->resolveAlerts($session, [LiveAlert::TEACHER_DROPPED, LiveAlert::NOT_STARTED]);
                    if (($session->settings['recording_enabled'] ?? false) && ! $session->isEnded()) {
                        StartServerRecordingJob::dispatch($session->id);
                    }
                }
                break;

            case 'participant_left':
                $count = isset($event['room']['numParticipants'])
                    ? (int) $event['room']['numParticipants']
                    : max(0, $session->live_participants_count - 1);
                $session->forceFill(['live_participants_count' => $count] + ($isTeacher ? ['teacher_disconnected_at' => $at] : []))->save();

                $reason = (string) ($event['participant']['disconnectReason'] ?? '');
                if ($reason === 'DUPLICATE_IDENTITY' || $reason === '2') {
                    $this->raise($session, LiveAlert::SHARED_ACCOUNT, 'critical',
                        "الحساب {$identity} دخل الحصة من جهازين في نفس الوقت (احتمال مشاركة حساب).",
                        ['identity' => $identity], "shared:{$session->id}:{$identity}");
                }
                if ($isTeacher && $session->status === ClassroomSession::STATUS_ACTIVE) {
                    $this->raise($session, LiveAlert::TEACHER_DROPPED, 'critical',
                        "انقطع الأستاذ عن الحصة «{$session->title}».", ['at' => $at->toIso8601String()]);
                }
                break;

            case 'egress_started':
                $session->forceFill(['recording_status' => 'recording'])->save();
                break;

            case 'egress_ended':
                $status = (string) ($event['egressInfo']['status'] ?? '');
                $failed = in_array($status, ['EGRESS_FAILED', 'EGRESS_ABORTED', '4', '5'], true);
                $session->forceFill(['recording_status' => $failed ? 'failed' : 'saved'])->save();
                if ($failed) {
                    $this->raise($session, LiveAlert::RECORDING_FAILED, 'warning',
                        "فشل تسجيل الحصة «{$session->title}»: " . ($event['egressInfo']['error'] ?? $status),
                        ['egress_id' => $event['egressInfo']['egressId'] ?? null]);
                }
                break;
        }
    }

    /* ------------------------------------------------------------------ periodic scan */

    /** Raises time-based alerts (class not started, low attendance). Run every minute. */
    public function scan(?Carbon $now = null): int
    {
        $now ??= now();
        $raised = 0;
        $grace = $this->settings->int('live.not_started_grace_minutes');

        // Scheduled classes that should have started.
        ClassroomSession::query()
            ->where('status', ClassroomSession::STATUS_SCHEDULED)
            ->whereBetween('scheduled_at', [$now->copy()->subHours(3), $now->copy()->subMinutes($grace)])
            ->with('teacher:id,name')
            ->each(function (ClassroomSession $session) use (&$raised, $now) {
                $late = (int) $session->scheduled_at->diffInMinutes($now);
                $raised += (int) $this->raise($session, LiveAlert::NOT_STARTED, 'warning',
                    "الحصة «{$session->title}» للأستاذ {$session->teacher?->name} لم تبدأ (تأخر {$late} دقيقة).",
                    ['late_minutes' => $late]);
            });

        // Active classes with low attendance after N minutes.
        $after = $this->settings->int('live.low_attendance_after_minutes');
        $threshold = $this->settings->int('live.low_attendance_percent');
        ClassroomSession::query()
            ->where('status', ClassroomSession::STATUS_ACTIVE)
            ->whereNotNull('cohort_id')
            ->where('started_at', '<=', $now->copy()->subMinutes($after))
            ->each(function (ClassroomSession $session) use (&$raised, $threshold) {
                $expected = CohortMember::where('cohort_id', $session->cohort_id)->where('status', 'active')->count();
                if ($expected < 3) {
                    return;
                }
                $present = $session->attendances()->where('role', 'student')->distinct('user_id')->count('user_id');
                $percent = (int) round($present * 100 / $expected);
                if ($percent < $threshold) {
                    $raised += (int) $this->raise($session, LiveAlert::LOW_ATTENDANCE, 'info',
                        "حضور ضعيف في «{$session->title}»: {$present} من {$expected} ({$percent}%).",
                        ['present' => $present, 'expected' => $expected, 'percent' => $percent]);
                }
            });

        // A class that ended no longer needs its open alerts.
        LiveAlert::open()
            ->whereHas('classroomSession', fn ($q) => $q->whereIn('status', [ClassroomSession::STATUS_ENDED, ClassroomSession::STATUS_CANCELLED]))
            ->whereIn('type', [LiveAlert::NOT_STARTED, LiveAlert::TEACHER_DROPPED, LiveAlert::LOW_ATTENDANCE, LiveAlert::SERVERS_FULL])
            ->update(['resolved_at' => $now]);

        return $raised;
    }

    /** Creates the alert unless the same one is already open. Returns true when created. */
    public function raise(ClassroomSession $session, string $type, string $severity, string $message, array $data = [], ?string $dedupe = null): bool
    {
        $dedupe ??= "{$type}:{$session->id}";
        $existing = LiveAlert::where('dedupe_key', $dedupe)->first();
        if ($existing) {
            if ($existing->resolved_at !== null && $type === LiveAlert::TEACHER_DROPPED) {
                $existing->update(['resolved_at' => null, 'resolved_by' => null, 'message' => $message, 'data' => $data]);

                return true;
            }

            return false;
        }

        LiveAlert::create([
            'classroom_session_id' => $session->id,
            'type' => $type,
            'severity' => $severity,
            'dedupe_key' => $dedupe,
            'message' => $message,
            'data' => $data,
        ]);

        return true;
    }

    public function resolveAlert(LiveAlert $alert, User $actor): void
    {
        $alert->update(['resolved_at' => now(), 'resolved_by' => $actor->id]);
    }

    private function resolveAlerts(ClassroomSession $session, array $types): void
    {
        LiveAlert::open()->where('classroom_session_id', $session->id)->whereIn('type', $types)->update(['resolved_at' => now()]);
    }

    /* ------------------------------------------------------------------ staff actions */

    public function terminate(ClassroomSession $session, string $reason, User $actor): ClassroomSession
    {
        $reason = TeacherReviewService::requireReason($reason);
        $before = ['status' => $session->status];
        $session->end();

        $remote = true;
        try {
            $rooms = $this->rooms->forSession($session);
            if ($rooms->isConfigured()) {
                $rooms->sendData($session->session_id, self::ADMIN_MESSAGE_TOPIC, [
                    'text' => 'أنهت إدارة المنصة هذه الحصة.',
                    'severity' => 'critical',
                ]);
                $rooms->deleteRoom($session->session_id);
            }
        } catch (Throwable $e) {
            $remote = false;
            Log::warning("Live Ops: closing LiveKit room {$session->session_id} failed: {$e->getMessage()}");
        }

        $this->audit->log('live.terminated', $session, $before, ['status' => $session->status, 'room_closed' => $remote], $reason, 'live.terminate', $actor);

        return $session;
    }

    public function removeParticipant(ClassroomSession $session, string $identity, string $reason, User $actor): void
    {
        $reason = TeacherReviewService::requireReason($reason);
        $this->assertIdentity($identity);
        $this->rooms->forSession($session)->removeParticipant($session->session_id, $identity);
        $this->audit->log('live.participant_removed', $session, after: ['identity' => $identity], reason: $reason, permission: 'live.kick', actor: $actor);
    }

    public function muteParticipant(ClassroomSession $session, string $identity, User $actor): int
    {
        $this->assertIdentity($identity);
        $muted = $this->rooms->forSession($session)->muteParticipantAudio($session->session_id, $identity);
        $this->audit->log('live.participant_muted', $session, after: ['identity' => $identity, 'tracks' => $muted], permission: 'live.kick', actor: $actor);

        return $muted;
    }

    public function sendMessage(ClassroomSession $session, string $text, User $actor): void
    {
        $text = trim($text);
        if ($text === '' || mb_strlen($text) > 300) {
            throw new AdminActionException('الرسالة يجب أن تكون بين 1 و300 حرف.');
        }
        $this->rooms->forSession($session)->sendData($session->session_id, self::ADMIN_MESSAGE_TOPIC, [
            'text' => $text,
            'severity' => 'info',
            'from' => 'إدارة المنصة',
            'sent_at' => now()->toIso8601String(),
        ]);
        $this->audit->log('live.message_sent', $session, after: ['text' => $text], permission: 'live.kick', actor: $actor);
    }

    /**
     * Token for the hidden monitoring view: subscribe only, never published, never listed to the
     * other participants (LiveKit `hidden` grant).
     *
     * @return array{token: string, server_url: string, room: string}
     */
    public function monitorToken(ClassroomSession $session, User $actor): array
    {
        $server = $this->tokens->forSession($session);
        $token = $server->generateJwt(
            identity: "monitor_{$actor->id}",
            name: 'مراقب',
            grants: [
                'room' => $session->session_id,
                'roomJoin' => true,
                'canPublish' => false,
                'canPublishData' => false,
                'canSubscribe' => true,
                'hidden' => true,
            ],
            metadata: ['role' => 'monitor'],
        );
        $this->audit->log('live.monitor_opened', $session, permission: 'live.monitor', actor: $actor);

        return ['token' => $token, 'server_url' => $server->getServerUrl(), 'room' => $session->session_id];
    }

    /** @return list<array{identity: string, name: string, role: string, joined_at: ?string, tracks: int}> */
    public function participants(ClassroomSession $session): array
    {
        $rooms = $this->rooms->forSession($session);
        if (! $rooms->isConfigured()) {
            return [];
        }
        try {
            $list = $rooms->listParticipants($session->session_id);
        } catch (Throwable $e) {
            Log::info("Live Ops: participants of {$session->session_id} unavailable: {$e->getMessage()}");

            return [];
        }

        return collect($list)
            ->reject(fn ($p) => str_starts_with((string) ($p['identity'] ?? ''), 'monitor_'))
            ->map(fn ($p) => [
                'identity' => (string) ($p['identity'] ?? ''),
                'name' => (string) ($p['name'] ?? ''),
                'role' => str_starts_with((string) ($p['identity'] ?? ''), 'teacher_') ? 'teacher' : 'student',
                'joined_at' => isset($p['joinedAt']) ? Carbon::createFromTimestamp((int) $p['joinedAt'])->toIso8601String() : null,
                'tracks' => count($p['tracks'] ?? []),
            ])
            ->values()
            ->all();
    }

    private function assertIdentity(string $identity): void
    {
        if (! preg_match('/^(student|teacher|parent|guest|attendee)_[A-Za-z0-9_-]+$/', $identity)) {
            throw new AdminActionException('معرّف المشارك غير صالح.');
        }
    }

    private function slimPayload(array $event): array
    {
        return array_filter([
            'room' => isset($event['room']) ? array_intersect_key($event['room'], array_flip(['name', 'sid', 'numParticipants', 'creationTime'])) : null,
            'participant' => isset($event['participant']) ? array_intersect_key($event['participant'], array_flip(['identity', 'name', 'sid', 'state', 'joinedAt', 'disconnectReason'])) : null,
            'track' => isset($event['track']) ? array_intersect_key($event['track'], array_flip(['sid', 'type', 'source'])) : null,
            'egressInfo' => isset($event['egressInfo']) ? array_intersect_key($event['egressInfo'], array_flip(['egressId', 'status', 'error', 'roomName'])) : null,
        ]);
    }
}
