<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\Role;
use App\Models\SessionSpeakingGrant;
use App\Models\User;
use App\Services\Admin\AuditLogger;
use App\Support\SessionParticipants;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Speaking mode: the teacher lets students publish their microphone. Students always join
 * listen-only; the right to speak is granted and revoked here, stored in
 * session_speaking_grants and pushed to LiveKit with UpdateParticipant.
 */
class SpeakingModeService
{
    /** LiveKit TrackSource names a granted student may publish. */
    public const SOURCES = ['MICROPHONE'];

    private const STUDENT_PREFIX = 'student_';

    public function __construct(
        private readonly LiveKitRoomService $rooms,
        private readonly AuditLogger $audit,
    ) {}

    public function maxOpenMics(): int
    {
        return max(1, (int) config('streaming.speaking.max_open_mics', 6));
    }

    public function openAllMaxStudents(): int
    {
        return max(1, (int) config('streaming.speaking.open_all_max_students', 30));
    }

    /** What the teacher's and students' apps need to show speaking mode. */
    public function settingsFor(ClassroomSession $session): array
    {
        return [
            'enabled' => $session->speakingModeEnabled(),
            'max_open_mics' => $this->maxOpenMics(),
            'open_all_max_students' => $this->openAllMaxStudents(),
        ];
    }

    public function state(ClassroomSession $session): array
    {
        $grants = $session->speakingGrants()->active()->with('student:id,name')->orderBy('granted_at')->get();

        return $this->settingsFor($session) + [
            'open_count' => $grants->count(),
            'grants' => $grants->map(fn (SessionSpeakingGrant $grant) => [
                'student_id' => $grant->student_id,
                'identity' => self::STUDENT_PREFIX . $grant->student_id,
                'name' => $grant->student?->name,
                'granted_at' => $grant->granted_at?->toIso8601String(),
            ])->values()->all(),
        ];
    }

    /** Open one student's microphone. Granting an already open microphone changes nothing. */
    public function grant(ClassroomSession $session, User $student, User $actor): SessionSpeakingGrant
    {
        $this->assertCanGrant($session);
        if (! $student->hasRole(Role::STUDENT) || ! SessionParticipants::allows($session, $student)) {
            throw new SpeakingModeException(SpeakingModeException::NOT_PARTICIPANT, 'هذا التلميذ ليس من المشاركين في هذه الحصة.', 422);
        }

        $grant = DB::transaction(function () use ($session, $student, $actor) {
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();

            $existing = $session->speakingGrants()->active()->where('student_id', $student->id)->first();
            if ($existing) {
                $this->push($session, $student->id, true);

                return $existing;
            }

            if ($session->speakingGrants()->active()->count() >= $this->maxOpenMics()) {
                throw new SpeakingModeException(
                    SpeakingModeException::LIMIT_REACHED,
                    "بلغت الحد الأقصى: {$this->maxOpenMics()} مايكات مفتوحة. أغلق مايكاً قبل فتح آخر.",
                );
            }

            $grant = $session->speakingGrants()->create([
                'student_id' => $student->id,
                'granted_by' => $actor->id,
                'granted_at' => now(),
            ]);
            $this->push($session, $student->id, true);

            return $grant;
        });

        if ($grant->wasRecentlyCreated) {
            $this->log('speaking.grant', $session, $actor, ['student_id' => $student->id]);
        }

        return $grant;
    }

    /** Close one student's microphone. Returns false when it was not open. */
    public function revoke(ClassroomSession $session, int $studentId, User $actor, string $reason = SessionSpeakingGrant::REASON_TEACHER): bool
    {
        $revoked = DB::transaction(function () use ($session, $studentId, $actor, $reason) {
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();

            $grant = $session->speakingGrants()->active()->where('student_id', $studentId)->first();
            if (! $grant) {
                return false;
            }
            $grant->forceFill(['revoked_at' => now(), 'revoked_by' => $actor->id, 'reason' => $reason])->save();
            $this->push($session, $studentId, false);

            return true;
        });

        if ($revoked) {
            $this->log('speaking.revoke', $session, $actor, ['student_id' => $studentId], $reason);
        }

        return $revoked;
    }

    /**
     * Open the microphones of the students in the room, in the order they joined, up to the
     * limit. Refused above the large-class threshold.
     *
     * @return array{opened: list<int>, skipped: list<int>}
     */
    public function openAll(ClassroomSession $session, User $actor): array
    {
        $this->assertCanGrant($session);

        $present = $this->studentsInRoom($session);
        if (count($present) > $this->openAllMaxStudents()) {
            throw new SpeakingModeException(
                SpeakingModeException::TOO_MANY_STUDENTS,
                "فتح المايك للجميع غير متاح فوق {$this->openAllMaxStudents()} تلميذاً. افتح المايكات واحداً واحداً.",
            );
        }

        $students = User::whereIn('id', $present)->get()->keyBy('id');
        $result = DB::transaction(function () use ($session, $actor, $present, $students) {
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();

            $open = $session->speakingGrants()->active()->pluck('student_id')->all();
            $slots = $this->maxOpenMics() - count($open);
            $opened = [];
            $skipped = [];
            foreach ($present as $studentId) {
                if (in_array($studentId, $open, true)) {
                    continue;
                }
                $student = $students->get($studentId);
                if (! $student || ! $student->hasRole(Role::STUDENT) || ! SessionParticipants::allows($session, $student)) {
                    continue;
                }
                if ($slots <= 0) {
                    $skipped[] = $studentId;
                    continue;
                }
                $session->speakingGrants()->create([
                    'student_id' => $studentId,
                    'granted_by' => $actor->id,
                    'granted_at' => now(),
                ]);
                $this->push($session, $studentId, true);
                $opened[] = $studentId;
                $slots--;
            }

            return ['opened' => $opened, 'skipped' => $skipped];
        });

        if ($result['opened'] !== []) {
            $this->log('speaking.open_all', $session, $actor, $result);
        }

        return $result;
    }

    /** Close every open microphone of the session. Returns how many were closed. */
    public function closeAll(ClassroomSession $session, User $actor, string $reason = SessionSpeakingGrant::REASON_CLOSE_ALL): int
    {
        $closed = DB::transaction(function () use ($session, $actor, $reason) {
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();

            $grants = $session->speakingGrants()->active()->get();
            foreach ($grants as $grant) {
                $grant->forceFill(['revoked_at' => now(), 'revoked_by' => $actor->id, 'reason' => $reason])->save();
                $this->push($session, $grant->student_id, false);
            }

            return $grants->pluck('student_id')->all();
        });

        if ($closed !== []) {
            $this->log('speaking.close_all', $session, $actor, ['student_ids' => $closed], $reason);
        }

        return count($closed);
    }

    /** Turn speaking mode on or off for a session. Turning it off closes every microphone. */
    public function setEnabled(ClassroomSession $session, bool $enabled, User $actor): void
    {
        if ($session->speakingModeEnabled() === $enabled) {
            return;
        }
        if (! $enabled) {
            $this->closeAll($session, $actor, SessionSpeakingGrant::REASON_MODE_DISABLED);
        }

        $session->forceFill(['settings' => array_merge($session->settings ?? [], ['speaking_mode_enabled' => $enabled])])->save();
        $this->log($enabled ? 'speaking.enable' : 'speaking.disable', $session, $actor, ['enabled' => $enabled]);
    }

    /**
     * Give a reconnecting student their microphone back when their grant is still active. Their
     * token is always listen-only, so the right to speak only ever comes from here.
     */
    public function reapply(ClassroomSession $session, string $identity): bool
    {
        $studentId = $this->studentIdOf($identity);
        if ($studentId === null || ! $session->speakingModeEnabled() || $session->isEnded()) {
            return false;
        }
        if (! $session->speakingGrants()->active()->where('student_id', $studentId)->exists()) {
            return false;
        }

        try {
            $this->push($session, $studentId, true);
        } catch (Throwable $e) {
            Log::warning('Speaking grant could not be reapplied', ['session' => $session->session_id, 'identity' => $identity, 'error' => $e->getMessage()]);

            return false;
        }

        return true;
    }

    /** The session is over: close every grant without calling LiveKit (the room is closing). */
    public function closeForEndedSession(ClassroomSession $session): int
    {
        return $session->speakingGrants()->active()->update([
            'revoked_at' => now(),
            'reason' => SessionSpeakingGrant::REASON_SESSION_ENDED,
        ]);
    }

    public function studentIdOf(string $identity): ?int
    {
        if (! str_starts_with($identity, self::STUDENT_PREFIX)) {
            return null;
        }
        $id = substr($identity, strlen(self::STUDENT_PREFIX));

        return ctype_digit($id) ? (int) $id : null;
    }

    private function assertCanGrant(ClassroomSession $session): void
    {
        if ($session->isEnded()) {
            throw new SpeakingModeException(SpeakingModeException::SESSION_ENDED, 'انتهت هذه الحصة.');
        }
        if (! $session->speakingModeEnabled()) {
            throw new SpeakingModeException(SpeakingModeException::DISABLED, 'وضع التحدث متوقف في هذه الحصة. فعّله أولاً.');
        }
    }

    /** @return list<int> students connected to the room, in the order they joined */
    private function studentsInRoom(ClassroomSession $session): array
    {
        try {
            $participants = $this->rooms->forSession($session)->listParticipants($session->session_id);
        } catch (StreamingNotConfiguredException $e) {
            throw $e;
        } catch (Throwable $e) {
            throw new SpeakingModeException(SpeakingModeException::LIVEKIT_FAILED, 'تعذّر الاتصال بخادم البث. حاول مرة أخرى.', 502);
        }

        usort($participants, fn ($a, $b) => (int) ($a['joinedAt'] ?? $a['joined_at'] ?? 0) <=> (int) ($b['joinedAt'] ?? $b['joined_at'] ?? 0));
        $ids = [];
        foreach ($participants as $participant) {
            $id = $this->studentIdOf((string) ($participant['identity'] ?? ''));
            if ($id !== null && ! in_array($id, $ids, true)) {
                $ids[] = $id;
            }
        }

        return $ids;
    }

    /** Tell LiveKit what the student may publish. */
    private function push(ClassroomSession $session, int $studentId, bool $canSpeak): void
    {
        try {
            $this->rooms->forSession($session)->updateParticipantPermission(
                $session->session_id,
                self::STUDENT_PREFIX . $studentId,
                $canSpeak,
                self::SOURCES,
                (bool) ($session->settings['allow_chat'] ?? true),
            );
        } catch (StreamingNotConfiguredException $e) {
            throw $e;
        } catch (Throwable $e) {
            throw new SpeakingModeException(SpeakingModeException::LIVEKIT_FAILED, 'تعذّر تطبيق التغيير على خادم البث. حاول مرة أخرى.', 502);
        }
    }

    private function log(string $action, ClassroomSession $session, User $actor, array $after, ?string $reason = null): void
    {
        $this->audit->log(action: $action, subject: $session, after: $after, reason: $reason, actor: $actor);
    }
}
