<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\ParentStudent;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Cache;
use App\Jobs\SendPushNotificationJob;

class NotificationService
{
    /**
     * Send a single notification to a user.
     */
    public function create(
        int $userId,
        string $type,
        string $title,
        string $body,
        array $data = []
    ): AppNotification {
        return AppNotification::create([
            'user_id' => $userId,
            'type' => $type,
            'title' => $title,
            'body' => $body,
            'data' => $data,
        ]);
    }

    /**
     * Notify all active students in a cohort.
     */
    public function notifyCohort(
        int $cohortId,
        string $type,
        string $title,
        string $body,
        array $data = []
    ): int {
        $studentIds = CohortMember::where('cohort_id', $cohortId)
            ->where('status', 'active')
            ->pluck('student_id')
            ->unique();

        if ($studentIds->isEmpty()) {
            return 0;
        }

        $now = now();
        $notifications = $studentIds->map(function (int $studentId) use ($type, $title, $body, $data, $now) {
            return [
                'user_id' => $studentId,
                'type' => $type,
                'title' => $title,
                'body' => $body,
                'data' => json_encode($data, JSON_UNESCAPED_UNICODE),
                'created_at' => $now,
                'updated_at' => $now,
            ];
        })->toArray();

        $this->insertMany($notifications);

        return count($notifications);
    }

    /**
     * Trigger live alerts when a classroom session goes live.
     */
    public function notifySessionLive(ClassroomSession $session): int
    {
        $teacher = $session->teacher ?? User::find($session->user_id);
        $teacherName = $teacher?->name ?? 'الأستاذ';
        $sessionTitle = $session->title;

        $targetStudentIds = collect();

        // 1. If linked to a cohort
        if ($session->cohort_id) {
            $cohortStudentIds = CohortMember::where('cohort_id', $session->cohort_id)
                ->where('status', 'active')
                ->pluck('student_id');
            $targetStudentIds = $targetStudentIds->merge($cohortStudentIds);
        }

        // 2. If linked to a course/lesson
        if ($session->lesson?->module?->course_id) {
            $courseId = $session->lesson->module->course_id;
            $courseStudentIds = Enrollment::where('course_id', $courseId)
                ->where('status', Enrollment::STATUS_ACTIVE)
                ->pluck('user_id');
            $targetStudentIds = $targetStudentIds->merge($courseStudentIds);
        }

        $uniqueStudentIds = $targetStudentIds->unique()->values();

        if ($uniqueStudentIds->isEmpty()) {
            return 0;
        }

        $alertData = [
            'session_id' => $session->session_id,
            'cohort_id' => $session->cohort_id,
            'teacher_name' => $teacherName,
            'is_live' => true,
            'priority' => 'high',
            'action' => 'join_live_room',
        ];

        $title = "🔴 الحصة المباشرة بدأت الآن!";
        $body = "الأستاذ {$teacherName} بدأ البث المباشر لحصة: {$sessionTitle}. انضم الآن للمشاركة والتفاعل.";

        $now = now();
        $notifications = [];

        foreach ($uniqueStudentIds as $studentId) {
            $notifications[] = [
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_LIVE_SESSION_STARTED,
                'title' => $title,
                'body' => $body,
                'data' => json_encode($alertData, JSON_UNESCAPED_UNICODE),
                'created_at' => $now,
                'updated_at' => $now,
            ];
        }

        // Also notify linked parents of these students
        $parentIds = ParentStudent::whereIn('student_id', $uniqueStudentIds)
            ->where('status', 'active')
            ->pluck('parent_id')
            ->unique();

        $parentTitle = "🎥 تنبيه ولي الأمر: بدأت حصة ابنكم المباشرة";
        $parentBody = "بدأت حصة ({$sessionTitle}) مع الأستاذ {$teacherName}. يمكنكم متابعة التزام ابنكم بالحضور عبر البوابة.";

        foreach ($parentIds as $parentId) {
            $notifications[] = [
                'user_id' => $parentId,
                'type' => AppNotification::TYPE_GUARDIAN_ALERT,
                'title' => $parentTitle,
                'body' => $parentBody,
                'data' => json_encode($alertData, JSON_UNESCAPED_UNICODE),
                'created_at' => $now,
                'updated_at' => $now,
            ];
        }

        if (!empty($notifications)) {
            $this->insertMany($notifications);
        }

        return count($notifications);
    }

    /**
     * Reminds the teacher, the active students and their parents before a class: once within 24 hours
     * of it and once within the last hour. Runs every minute, and when a class is created or moved.
     */
    public function dispatchUpcomingSessionReminders(): int
    {
        // One run at a time, otherwise two runs would both find that nobody was reminded yet.
        $lock = Cache::lock('session-reminders', 300);
        if (! $lock->get()) {
            return 0; // the other run, or the one of the next minute, sends them
        }

        try {
            return ClassroomSession::with(['teacher:id,name', 'cohort:id,name,subject'])
                ->where('status', ClassroomSession::STATUS_SCHEDULED)
                ->where('scheduled_at', '>', now())
                ->where('scheduled_at', '<=', now()->addHours(24))
                ->orderBy('scheduled_at')
                ->get()
                ->sum(fn (ClassroomSession $session) => $this->remindOfSession($session));
        } finally {
            $lock->release();
        }
    }

    private function remindOfSession(ClassroomSession $session): int
    {
        $now = now();
        $minutesLeft = max(1, (int) $now->diffInMinutes($session->scheduled_at, false));
        $window = $minutesLeft <= 60 ? 'pre_1h' : 'pre_24h';
        $at = $session->scheduled_at->toIso8601String();

        // Nothing to do while the same people have had this reminder: true almost every minute.
        $audience = $this->sessionAudience($session);
        $people = $audience['students']->merge($audience['parents'])->push((int) $session->user_id)->unique()->values();
        $doneKey = "reminded:{$session->session_id}:{$window}:{$session->scheduled_at->getTimestamp()}";
        $fingerprint = md5($people->sort()->implode(','));
        if (Cache::get($doneKey) === $fingerprint) {
            return 0;
        }

        $reminded = AppNotification::forSession($session->session_id)
            ->where('data->reminder_window', $window)
            ->where('data->scheduled_at', $at)
            ->pluck('user_id')->flip();

        $teacherName = $session->teacher?->name ?? 'الأستاذ';
        $cohortName = $session->cohort?->name ?? 'الفوج الدراسي';
        $time = $this->formatLocal($session->scheduled_at);
        $remaining = $minutesLeft <= 60 ? "بعد {$minutesLeft} دقيقة" : 'خلال أقل من 24 ساعة';
        $data = json_encode([
            'session_id' => $session->session_id,
            'cohort_id' => $session->cohort_id,
            'reminder_window' => $window,
            'scheduled_at' => $at,
        ], JSON_UNESCAPED_UNICODE);

        $rows = [];
        $add = function (int $userId, string $type, string $title, string $body) use (&$rows, $reminded, $data, $now) {
            if (! $reminded->has($userId)) {
                $rows[$userId] ??= [
                    'user_id' => $userId, 'type' => $type, 'title' => $title, 'body' => $body,
                    'data' => $data, 'created_at' => $now, 'updated_at' => $now,
                ];
            }
        };
        $forStudents = "حصة {$cohortName} مع الأستاذ {$teacherName} تبدأ بتاريخ {$time} ({$remaining}).";
        $add((int) $session->user_id, 'session', "⏰ تذكير بحصة مجدولة: {$session->title}", "حصتك مع {$cohortName} تبدأ بتاريخ {$time} ({$remaining}).");
        foreach ($audience['students'] as $studentId) {
            $add($studentId, AppNotification::TYPE_LIVE_SESSION_STARTING, "⏰ اقترب موعد حصة: {$session->title}", $forStudents);
        }
        foreach ($audience['parents'] as $parentId) {
            $add($parentId, AppNotification::TYPE_GUARDIAN_ALERT, "⏰ تذكير بحصة قادمة لابنكم: {$session->title}", $forStudents);
        }

        $this->insertMany(array_values($rows));
        Cache::put($doneKey, $fingerprint, $session->scheduled_at->copy()->addHour());

        $cache = app(CacheManagerService::class);
        foreach (array_keys($rows) as $userId) {
            $userId === (int) $session->user_id ? $cache->invalidateTeacher($userId) : $cache->invalidateStudent($userId);
        }

        return count($rows);
    }

    /**
     * Bulk-insert notification rows and push them to devices, grouped by identical content
     * so a cohort-wide alert costs one queued job instead of one per student.
     *
     * @param  array<int, array<string, mixed>>  $rows  rows with JSON-encoded 'data'
     */
    public function insertMany(array $rows): void
    {
        if (empty($rows)) {
            return;
        }

        // PostgreSQL accepts 65535 values in one statement.
        foreach (array_chunk($rows, 1000) as $chunk) {
            AppNotification::insert($chunk);
        }

        $groups = [];
        foreach ($rows as $row) {
            $key = md5($row['type'].'|'.$row['title'].'|'.$row['body'].'|'.($row['data'] ?? ''));
            $groups[$key] ??= ['row' => $row, 'users' => []];
            $groups[$key]['users'][] = (int) $row['user_id'];
        }

        foreach ($groups as $group) {
            $row = $group['row'];
            $data = is_string($row['data'] ?? null) ? (json_decode($row['data'], true) ?: []) : (array) ($row['data'] ?? []);
            SendPushNotificationJob::dispatchIfEnabled($group['users'], (string) $row['title'], (string) $row['body'], (string) $row['type'], $data);
        }
    }

    /**
     * Format a stored (UTC) datetime in the users' timezone for notification texts.
     */
    public function formatLocal(Carbon|\DateTimeInterface $at, string $format = 'Y-m-d H:i'): string
    {
        return Carbon::instance($at)->copy()->timezone(config('notifications.display_timezone', 'Africa/Algiers'))->format($format);
    }

    /**
     * Remove every reminder / "live now" / schedule notice that points to a session, so users
     * never see an outdated time or an alert for a class that was moved, cancelled or is over.
     */
    public function retireSessionNotifications(string $sessionId): int
    {
        return AppNotification::forSession($sessionId)
            ->whereIn('type', AppNotification::SESSION_BOUND_TYPES)
            ->delete();
    }

    /**
     * Active students of the session (cohort members and/or course enrollees) and their linked parents.
     *
     * @return array{students: Collection<int,int>, parents: Collection<int,int>}
     */
    public function sessionAudience(ClassroomSession $session): array
    {
        $studentIds = collect();
        if ($session->cohort_id) {
            $studentIds = $studentIds->merge(
                CohortMember::where('cohort_id', $session->cohort_id)->where('status', 'active')->pluck('student_id')
            );
        }
        $courseId = $session->lesson?->module?->course_id;
        if ($courseId) {
            $studentIds = $studentIds->merge(
                Enrollment::where('course_id', $courseId)->where('status', Enrollment::STATUS_ACTIVE)->pluck('user_id')
            );
        }
        $studentIds = $studentIds->map(fn ($id) => (int) $id)->unique()->values();

        $parentIds = $studentIds->isEmpty()
            ? collect()
            : ParentStudent::whereIn('student_id', $studentIds)->where('status', 'active')->pluck('parent_id')->map(fn ($id) => (int) $id)->unique()->values();

        return ['students' => $studentIds, 'parents' => $parentIds];
    }

    /**
     * A session's date/time changed: drop the outdated notices, tell students and parents the new
     * time, and let the reminder loop schedule fresh 24h/1h reminders for the new slot.
     */
    public function notifySessionRescheduled(ClassroomSession $session, string $teacherName, ?string $cohortName = null): int
    {
        $this->retireSessionNotifications($session->session_id);

        if (! $session->scheduled_at) {
            return 0;
        }

        $when = $this->formatLocal($session->scheduled_at);
        $label = $cohortName ?: ($session->cohort?->name ?? 'الحصة');
        $data = json_encode([
            'session_id' => $session->session_id,
            'cohort_id' => $session->cohort_id,
            'scheduled_at' => $session->scheduled_at->toIso8601String(),
            'action' => 'open_session',
        ], JSON_UNESCAPED_UNICODE);

        $audience = $this->sessionAudience($session);
        $now = now();
        $rows = [];
        foreach ($audience['students'] as $studentId) {
            $rows[] = [
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_SESSION_RESCHEDULED,
                'title' => "تغيير موعد الحصة: {$label}",
                'body' => "قام الأستاذ {$teacherName} بتغيير موعد حصة \"{$session->title}\" إلى {$when}.",
                'data' => $data, 'created_at' => $now, 'updated_at' => $now,
            ];
        }
        foreach ($audience['parents'] as $parentId) {
            $rows[] = [
                'user_id' => $parentId,
                'type' => AppNotification::TYPE_SESSION_RESCHEDULED,
                'title' => "تغيير موعد حصة ابنكم: {$label}",
                'body' => "أصبحت حصة \"{$session->title}\" مع الأستاذ {$teacherName} بتاريخ {$when}.",
                'data' => $data, 'created_at' => $now, 'updated_at' => $now,
            ];
        }
        $this->insertMany($rows);

        if ($session->scheduled_at->isFuture() && $session->scheduled_at->lte(now()->addHours(24))) {
            $this->dispatchUpcomingSessionReminders();
        }

        return count($rows);
    }

    /**
     * A not-yet-held session was cancelled or deleted: retire its notices and announce the cancellation.
     *
     * @param  array{students: Collection<int,int>, parents: Collection<int,int>}|null  $audience  pass it when the session row is already gone
     */
    public function notifySessionCancelled(ClassroomSession $session, string $teacherName, ?array $audience = null, ?string $cohortName = null): int
    {
        $this->retireSessionNotifications($session->session_id);

        $audience ??= $this->sessionAudience($session);
        $label = $cohortName ?: ($session->cohort?->name ?? 'الحصة');
        $when = $session->scheduled_at ? ' المقررة بتاريخ '.$this->formatLocal($session->scheduled_at) : '';
        $data = json_encode([
            'session_id' => $session->session_id,
            'cohort_id' => $session->cohort_id,
            'action' => 'none',
        ], JSON_UNESCAPED_UNICODE);

        $now = now();
        $rows = [];
        foreach ($audience['students'] as $studentId) {
            $rows[] = [
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_SESSION_CANCELLED,
                'title' => "إلغاء حصة: {$label}",
                'body' => "ألغى الأستاذ {$teacherName} حصة \"{$session->title}\"{$when}.",
                'data' => $data, 'created_at' => $now, 'updated_at' => $now,
            ];
        }
        foreach ($audience['parents'] as $parentId) {
            $rows[] = [
                'user_id' => $parentId,
                'type' => AppNotification::TYPE_SESSION_CANCELLED,
                'title' => "إلغاء حصة ابنكم: {$label}",
                'body' => "تم إلغاء حصة \"{$session->title}\"{$when} مع الأستاذ {$teacherName}.",
                'data' => $data, 'created_at' => $now, 'updated_at' => $now,
            ];
        }
        $this->insertMany($rows);

        return count($rows);
    }

    /**
     * Housekeeping run by the reminders loop: delete notices of sessions that are over, cancelled,
     * deleted or whose slot passed without starting, so bells do not keep old alerts forever.
     */
    public function pruneObsoleteSessionNotifications(): int
    {
        $grace = (int) config('notifications.retire_grace_minutes', 30);
        $now = now();

        $sessionIds = AppNotification::whereIn('type', AppNotification::SESSION_BOUND_TYPES)
            ->where('created_at', '>=', $now->copy()->subDays(30))
            ->get(['data'])
            ->map(fn (AppNotification $n) => is_array($n->data) ? ($n->data['session_id'] ?? null) : null)
            ->filter()
            ->unique()
            ->values();

        if ($sessionIds->isEmpty()) {
            return 0;
        }

        $sessions = ClassroomSession::whereIn('session_id', $sessionIds)->get()->keyBy('session_id');
        $retired = 0;

        foreach ($sessionIds as $sessionId) {
            $session = $sessions->get($sessionId);
            $obsolete = false;

            if (! $session || $session->status === ClassroomSession::STATUS_CANCELLED) {
                $obsolete = true;
            } elseif ($session->status === ClassroomSession::STATUS_ENDED) {
                $endedAt = $session->ended_at ?? $session->updated_at;
                $obsolete = $endedAt === null || $endedAt->copy()->addMinutes($grace)->lte($now);
            } elseif ($session->status === ClassroomSession::STATUS_SCHEDULED && $session->scheduled_at) {
                $duration = (int) (($session->settings['duration_minutes'] ?? null) ?: 120);
                $obsolete = $session->scheduled_at->copy()->addMinutes($duration + $grace)->lte($now);
            }

            if ($obsolete) {
                $retired += $this->retireSessionNotifications($sessionId);
            }
        }

        return $retired;
    }
}
