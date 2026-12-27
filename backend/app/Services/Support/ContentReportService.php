<?php

namespace App\Services\Support;

use App\Models\AppNotification;
use App\Models\CaseMessage;
use App\Models\ClassroomMessage;
use App\Models\ClassroomSession;
use App\Models\CohortChatMessage;
use App\Models\ContentReport;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\TeacherReviewService;
use App\Services\Admin\UserAdminService;
use App\Services\MediaCleanupService;
use App\Support\SessionParticipants;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/**
 * Reports about behaviour or content. Handling a report and closing it are two different things:
 * every tool here can be used while it stays open, and only finish() closes it.
 */
class ContentReportService
{
    private const PERMISSION = 'content.moderate';

    public function __construct(
        private readonly CaseConversation $conversation,
        private readonly UserAdminService $users,
        private readonly AuditLogger $audit,
    ) {}

    /**
     * @param  array{reason: string, details?: ?string, reported_user_id?: ?int, classroom_session_id?: ?int,
     *     classroom_message_id?: ?int, cohort_chat_message_id?: ?int}  $input
     */
    public function submit(User $reporter, array $input): ContentReport
    {
        $target = $this->target($reporter, $input);
        if (($target['reported_user_id'] ?? null) === $reporter->id) {
            throw new AdminActionException('لا يمكنك الإبلاغ عن نفسك.');
        }

        return DB::transaction(function () use ($reporter, $input, $target) {
            User::whereKey($reporter->id)->lockForUpdate()->first();
            // The same thing reported twice is one report, not two.
            $same = array_filter($target, fn ($value, $key) => $value !== null && $key !== 'reported_text', ARRAY_FILTER_USE_BOTH);
            $open = $same ? ContentReport::open()->where('reporter_id', $reporter->id)->where($same)->where('reason', $input['reason'])->first() : null;
            if ($open) {
                if (filled($input['details'] ?? null) && $input['details'] !== $open->details) {
                    $this->reply($open, $reporter, $input['details']);
                }

                return $open;
            }

            $report = ContentReport::create($target + [
                'reporter_id' => $reporter->id,
                'reason' => $input['reason'],
                'details' => $input['details'] ?? null,
                'status' => ContentReport::STATUS_NEW,
            ]);
            $this->tellStaff($report, 'بلاغ جديد', $report->details ?? $report->reported_text);

            return $report;
        });
    }

    public function reply(ContentReport $report, User $user, ?string $message, ?UploadedFile $image = null): CaseMessage
    {
        return DB::transaction(function () use ($report, $user, $message, $image) {
            $report = $this->locked($report);
            $wasAnswering = $report->messages()->get()->last()?->from_staff !== false;
            $sent = $this->conversation->add($report, $user, false, $message, $image);
            $report->touch();
            if ($wasAnswering) {
                $this->tellStaff($report, 'رد جديد من صاحب بلاغ', $message);
            }

            return $sent;
        });
    }

    public function messageReporter(ContentReport $report, User $actor, string $message): void
    {
        $this->handle($report, function (ContentReport $report) use ($actor, $message) {
            $this->conversation->add($report, $actor, true, $message);
            $this->conversation->tellUser($report, 'رسالة من الإدارة حول بلاغك 💬', $message);
            $this->audit->log('report.reporter_messaged', $report, reason: Str::limit($message, 300), permission: self::PERMISSION, actor: $actor);
        });
    }

    public function deleteMessage(ContentReport $report, User $actor, string $reason): void
    {
        $reason = TeacherReviewService::requireReason($reason);
        $this->handle($report, function (ContentReport $report) use ($actor, $reason) {
            $message = $report->classroomMessage ?? $report->cohortChatMessage
                ?? throw new AdminActionException('لا توجد رسالة مرتبطة بهذا البلاغ، أو حُذفت من قبل.');
            // The text stays in the report as evidence.
            $report->update(['reported_text' => $report->reported_text ?? self::textOf($message)]);
            if ($message instanceof CohortChatMessage) {
                $cleanup = app(MediaCleanupService::class);
                $cleanup->deleteAfterCommit($cleanup->filesOfChatMessage($message));
            }
            $message->delete();
            $this->audit->log('report.message_deleted', $report, ['text' => $report->reported_text], reason: $reason, permission: self::PERMISSION, actor: $actor);
        });
    }

    /** The warned person reads the text; who reported them is never said. */
    public function warn(ContentReport $report, User $actor, string $text): void
    {
        $text = TeacherReviewService::requireReason($text);
        $this->handle($report, function (ContentReport $report) use ($actor, $text) {
            $person = $this->personOf($report);
            AppNotification::create([
                'user_id' => $person->id,
                'type' => 'moderation_warning',
                'title' => 'تنبيه من إدارة المنصة ⚠️',
                'body' => $text,
            ]);
            $this->audit->log('report.person_warned', $report, after: ['person' => $person->name, 'person_id' => $person->id], reason: $text, permission: self::PERMISSION, actor: $actor);
        });
    }

    public function setPerson(ContentReport $report, User $actor, int $userId): void
    {
        $this->handle($report, function (ContentReport $report) use ($actor, $userId) {
            $person = User::find($userId) ?? throw new AdminActionException('الحساب غير موجود.');
            if ($person->id === $report->reporter_id) {
                throw new AdminActionException('هذا هو صاحب البلاغ نفسه.');
            }
            $before = ['person' => $report->reportedUser?->name];
            $report->update(['reported_user_id' => $person->id]);
            $report->setRelation('reportedUser', $person);
            $this->audit->log('report.person_set', $report, $before, ['person' => $person->name, 'person_id' => $person->id], permission: self::PERMISSION, actor: $actor);
        });
    }

    public function suspendPerson(ContentReport $report, User $actor, string $reason): void
    {
        $this->handle($report, function (ContentReport $report) use ($actor, $reason) {
            $person = $this->personOf($report);
            $this->users->suspend($person, $reason, $actor);
            $this->audit->log('report.person_suspended', $report, after: ['person' => $person->name, 'person_id' => $person->id], reason: $reason, permission: 'users.suspend', actor: $actor);
        });
    }

    public function reactivatePerson(ContentReport $report, User $actor, string $reason): void
    {
        $this->handle($report, function (ContentReport $report) use ($actor, $reason) {
            $person = $this->personOf($report);
            $this->users->reactivate($person, $reason, $actor);
            $this->audit->log('report.person_reactivated', $report, after: ['person' => $person->name, 'person_id' => $person->id], reason: $reason, permission: 'users.suspend', actor: $actor);
        });
    }

    /** The only step that closes the report. The note stays internal; the reporter reads the message. */
    public function finish(ContentReport $report, User $actor, bool $founded, string $note, string $toReporter): void
    {
        $note = TeacherReviewService::requireReason($note);
        $toReporter = TeacherReviewService::requireReason($toReporter);
        DB::transaction(function () use ($report, $actor, $founded, $note, $toReporter) {
            $report = $this->locked($report);
            $before = ['status' => $report->status];
            $this->conversation->add($report, $actor, true, $toReporter);
            $report->update([
                'status' => $founded ? ContentReport::STATUS_RESOLVED : ContentReport::STATUS_DISMISSED,
                'resolved_by' => $actor->id,
                'resolved_at' => now(),
                'resolution_note' => $note,
            ]);
            $this->conversation->tellUser($report, 'انتهت مراجعة بلاغك', $toReporter);
            $this->audit->log("report.{$report->status}", $report, $before, ['status' => $report->status], $note, self::PERMISSION, $actor);
        });
    }

    public function reopen(ContentReport $report, User $actor, string $reason): void
    {
        $reason = TeacherReviewService::requireReason($reason);
        DB::transaction(function () use ($report, $actor, $reason) {
            $report = ContentReport::whereKey($report->id)->lockForUpdate()->firstOrFail();
            if ($report->isOpen()) {
                throw new AdminActionException('هذا البلاغ مفتوح.');
            }
            $before = ['status' => $report->status];
            $report->update(['status' => ContentReport::STATUS_IN_PROGRESS, 'resolved_by' => null, 'resolved_at' => null, 'resolution_note' => null]);
            $this->audit->log('report.reopened', $report, $before, ['status' => $report->status], $reason, self::PERMISSION, $actor);
        });
    }

    public static function textOf(ClassroomMessage|CohortChatMessage $message): string
    {
        if ($message instanceof ClassroomMessage) {
            return (string) $message->message;
        }

        return collect([$message->text, $message->image_url ? 'صورة' : null, $message->file_name, $message->link_url])
            ->filter()->implode("\n") ?: 'رسالة فارغة';
    }

    /** What is reported: the person behind a message comes from the message, not from the app. */
    private function target(User $reporter, array $input): array
    {
        if ($id = $input['cohort_chat_message_id'] ?? null) {
            $message = CohortChatMessage::with('cohort')->findOrFail($id);
            $this->mustSee($message->cohort !== null && $this->isInCohort($message->cohort, $reporter));

            return ['cohort_chat_message_id' => $message->id, 'reported_user_id' => $message->sender_id, 'reported_text' => self::textOf($message)];
        }
        if ($id = $input['classroom_message_id'] ?? null) {
            $message = ClassroomMessage::with('session')->findOrFail($id);
            $this->mustSee($message->session !== null && SessionParticipants::allows($message->session, $reporter));

            return ['classroom_message_id' => $message->id, 'classroom_session_id' => $message->session->id,
                'reported_user_id' => $message->user_id, 'reported_text' => self::textOf($message)];
        }

        $session = ($id = $input['classroom_session_id'] ?? null) ? ClassroomSession::findOrFail($id) : null;
        if ($session) {
            $this->mustSee(SessionParticipants::allows($session, $reporter));
        }

        return ['reported_user_id' => $input['reported_user_id'] ?? null, 'classroom_session_id' => $session?->id];
    }

    private function isInCohort(StudyCohort $cohort, User $user): bool
    {
        return $cohort->teacher_id === $user->id || $cohort->hasStudent($user->id) || $user->role === 'admin';
    }

    private function mustSee(bool $allowed): void
    {
        if (! $allowed) {
            throw new AdminActionException('لا يمكنك الإبلاغ عن رسالة أو حصة لا تصل إليها.', 403);
        }
    }

    /** Using any tool shows the others that someone is on it; the report stays open. */
    private function handle(ContentReport $report, callable $work): void
    {
        DB::transaction(function () use ($report, $work) {
            $report = $this->locked($report);
            $work($report);
            $report->update(['status' => ContentReport::STATUS_IN_PROGRESS]);
        });
    }

    private function locked(ContentReport $report): ContentReport
    {
        $report = ContentReport::whereKey($report->id)->lockForUpdate()->firstOrFail();
        if (! $report->isOpen()) {
            throw new AdminActionException('أُنهي هذا البلاغ. أعد فتحه أولاً.');
        }

        return $report;
    }

    private function personOf(ContentReport $report): User
    {
        return $report->reportedUser ?? throw new AdminActionException('حدد أولاً الشخص المُبلَّغ عنه.');
    }

    private function tellStaff(ContentReport $report, string $title, ?string $text): void
    {
        $this->conversation->tellStaff(self::PERMISSION, $title, "{$report->reporter?->name}: {$report->reasonLabel()}. " . Str::limit((string) $text, 150), ['report_id' => $report->id]);
    }
}
