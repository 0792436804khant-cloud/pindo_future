<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\ParentStudent;
use App\Models\StudyCohort;
use App\Models\User;
use Illuminate\Support\Collection;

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

        AppNotification::insert($notifications);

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
            AppNotification::insert($notifications);
        }

        return count($notifications);
    }

    /**
     * Dispatch pre-session upcoming reminders (24h & 1h windows) before scheduled start time
     * to Teacher, Active Students, and Linked Parents with strict per-window deduplication.
     */
    public function dispatchUpcomingSessionReminders(?int $onlyForUserId = null): int
    {
        $now = now();
        $horizon = $now->copy()->addHours(24);

        $upcomingSessions = ClassroomSession::with(['teacher:id,name', 'cohort:id,name,subject'])
            ->where('status', ClassroomSession::STATUS_SCHEDULED)
            ->whereNotNull('scheduled_at')
            ->where('scheduled_at', '>', $now)
            ->where('scheduled_at', '<=', $horizon)
            ->orderBy('scheduled_at', 'asc')
            ->get();

        if ($upcomingSessions->isEmpty()) {
            return 0;
        }

        $recentNotifications = AppNotification::where('created_at', '>=', $now->copy()->subHours(30))
            ->when($onlyForUserId, fn ($q) => $q->where('user_id', $onlyForUserId))
            ->get(['user_id', 'data']);

        $sentLookup = [];
        foreach ($recentNotifications as $n) {
            $d = is_array($n->data) ? $n->data : [];
            if (! empty($d['session_id']) && ! empty($d['reminder_window'])) {
                $sentLookup["{$n->user_id}:{$d['session_id']}:{$d['reminder_window']}"] = true;
            }
        }

        $rowsToInsert = [];
        $cache = app(CacheManagerService::class);
        $teachersToInvalidate = [];
        $studentsToInvalidate = [];

        foreach ($upcomingSessions as $session) {
            $minutesLeft = max(1, (int) $now->diffInMinutes($session->scheduled_at, false));
            $window = $minutesLeft <= 60 ? 'pre_1h' : 'pre_24h';

            $teacherName = $session->teacher?->name ?? 'الأستاذ';
            $cohortName = $session->cohort?->name ?? 'الفوج الدراسي';
            $timeFormatted = $session->scheduled_at->format('Y-m-d H:i');
            $remainingLabel = $minutesLeft <= 60
                ? "بعد {$minutesLeft} دقيقة"
                : 'خلال أقل من 24 ساعة';

            // 1. Teacher Reminder
            $teacherKey = "{$session->user_id}:{$session->session_id}:{$window}";
            if ((! $onlyForUserId || $onlyForUserId === $session->user_id) && ! isset($sentLookup[$teacherKey])) {
                $sentLookup[$teacherKey] = true;
                $rowsToInsert[] = [
                    'user_id' => $session->user_id,
                    'type' => 'session',
                    'title' => "⏰ تذكير بحصة مجدولة: {$session->title}",
                    'body' => "حصتك مع {$cohortName} تبدأ بتاريخ {$timeFormatted} ({$remainingLabel}).",
                    'data' => json_encode([
                        'session_id' => $session->session_id,
                        'cohort_id' => $session->cohort_id,
                        'reminder_window' => $window,
                        'scheduled_at' => $session->scheduled_at->toIso8601String(),
                    ], JSON_UNESCAPED_UNICODE),
                    'created_at' => $now,
                    'updated_at' => $now,
                ];
                $teachersToInvalidate[$session->user_id] = true;
            }

            // 2. Cohort / Course Active Students + Linked Parents Reminders
            $studentIds = collect();
            if ($session->cohort_id) {
                $studentIds = CohortMember::where('cohort_id', $session->cohort_id)
                    ->where('status', 'active')
                    ->pluck('student_id');
            }
            if ($session->lesson?->module?->course_id) {
                $courseStudentIds = Enrollment::where('course_id', $session->lesson->module->course_id)
                    ->where('status', Enrollment::STATUS_ACTIVE)
                    ->pluck('user_id');
                $studentIds = $studentIds->merge($courseStudentIds);
            }

            $uniqueStudentIds = $studentIds->unique()->values();
            if ($uniqueStudentIds->isEmpty()) {
                continue;
            }

            foreach ($uniqueStudentIds as $studentId) {
                $sKey = "{$studentId}:{$session->session_id}:{$window}";
                if ((! $onlyForUserId || $onlyForUserId === (int) $studentId) && ! isset($sentLookup[$sKey])) {
                    $sentLookup[$sKey] = true;
                    $rowsToInsert[] = [
                        'user_id' => $studentId,
                        'type' => AppNotification::TYPE_LIVE_SESSION_STARTING,
                        'title' => "⏰ اقترب موعد حصة: {$session->title}",
                        'body' => "حصة {$cohortName} مع الأستاذ {$teacherName} تبدأ بتاريخ {$timeFormatted} ({$remainingLabel}).",
                        'data' => json_encode([
                            'session_id' => $session->session_id,
                            'cohort_id' => $session->cohort_id,
                            'reminder_window' => $window,
                            'scheduled_at' => $session->scheduled_at->toIso8601String(),
                        ], JSON_UNESCAPED_UNICODE),
                        'created_at' => $now,
                        'updated_at' => $now,
                    ];
                    $studentsToInvalidate[(int) $studentId] = true;
                }
            }

            $parentIds = ParentStudent::whereIn('student_id', $uniqueStudentIds)
                ->where('status', 'active')
                ->pluck('parent_id')
                ->unique();

            foreach ($parentIds as $parentId) {
                $pKey = "{$parentId}:{$session->session_id}:{$window}";
                if ((! $onlyForUserId || $onlyForUserId === (int) $parentId) && ! isset($sentLookup[$pKey])) {
                    $sentLookup[$pKey] = true;
                    $rowsToInsert[] = [
                        'user_id' => $parentId,
                        'type' => AppNotification::TYPE_GUARDIAN_ALERT,
                        'title' => "⏰ تذكير بحصة قادمة لابنكم: {$session->title}",
                        'body' => "حصة {$cohortName} مع الأستاذ {$teacherName} تبدأ بتاريخ {$timeFormatted} ({$remainingLabel}).",
                        'data' => json_encode([
                            'session_id' => $session->session_id,
                            'cohort_id' => $session->cohort_id,
                            'reminder_window' => $window,
                            'scheduled_at' => $session->scheduled_at->toIso8601String(),
                        ], JSON_UNESCAPED_UNICODE),
                        'created_at' => $now,
                        'updated_at' => $now,
                    ];
                }
            }
        }

        if (! empty($rowsToInsert)) {
            AppNotification::insert($rowsToInsert);
            foreach (array_keys($teachersToInvalidate) as $tId) {
                $cache->invalidateTeacher((int) $tId);
            }
            foreach (array_keys($studentsToInvalidate) as $sId) {
                $cache->invalidateStudent((int) $sId);
            }
        }

        return count($rowsToInsert);
    }
}
