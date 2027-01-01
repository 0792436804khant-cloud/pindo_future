<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortAttendanceRecord;
use App\Models\CohortAttendanceSession;
use App\Services\CacheManagerService;
use App\Services\Cohorts\ExtraSessionService;
use App\Services\CohortSessionSyncService;
use App\Services\NotificationService;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class CohortAttendanceController extends Controller
{
    /**
     * Get real enrolled students, synchronized chronologically-ordered sessions,
     * cycle quota division, and saved attendance records.
     */
    public function index(int $id, Request $request, CohortSessionSyncService $syncService): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        // Automatically keep Attendance Sheet synced with all Teacher Schedule sessions
        $syncService->syncCohortSessions($cohort);

        $rawMonth = (string) $request->query('month', 'all');
        $monthKey = $rawMonth === 'all' || preg_match('/^\d{4}-\d{2}$/', $rawMonth)
            ? $rawMonth
            : 'all';

        $includedQuota = max(1, (int) ($cohort->included_sessions_count ?? 8));

        $members = $cohort->members()
            ->where('status', 'active')
            ->with('student:id,name,email,student_id')
            ->orderBy('joined_at', 'asc')
            ->get()
            ->values()
            ->map(function ($m, int $index) use ($includedQuota): array {
                $attended = max(0, (int) ($m->sessions_attended ?? 0));
                $quota = $m->hasUnlimitedSessions() ? max($includedQuota, $attended + 1) : max(1, (int) ($m->sessions_quota ?? $includedQuota));

                return [
                    'number' => $index + 1,
                    'student_id' => $m->student_id,
                    'student_code' => $m->student?->student_id,
                    'name' => $m->student?->name ?? ('طالب #' . $m->student_id),
                    'email' => $m->student?->email ?? '',
                    'package_type' => $m->package_type ?? 'full_bundle',
                    'sessions_quota' => $quota,
                    'unlimited_sessions' => $m->hasUnlimitedSessions(),
                    'sessions_attended' => $attended,
                    'sessions_absent' => (int) $m->sessions_absent,
                    'first_session_number' => (int) ($m->first_session_number ?? 1),
                    'last_session_number' => (int) ($m->last_session_number ?? $quota),
                    'joined_at' => $m->joined_at?->toIso8601String(),
                ];
            });

        $sessionsQuery = CohortAttendanceSession::where('cohort_id', $cohort->id)
            ->with('classroomSession:id,session_id,status');

        if ($monthKey !== 'all') {
            $sessionsQuery->where('month_key', $monthKey);
        }

        $regularCounter = 0;
        $sessions = $sessionsQuery
            ->orderByRaw('COALESCE(scheduled_at, session_date) asc')
            ->orderBy('id', 'asc')
            ->get()
            ->map(function (CohortAttendanceSession $s) use ($includedQuota, &$regularCounter): array {
                $category = $s->session_category ?? ClassroomSession::CATEGORY_REGULAR;
                $cycleIndex = null;
                $sessionNumber = $s->session_number;

                if ($category === ClassroomSession::CATEGORY_REGULAR) {
                    $regularCounter++;
                    $sessionNumber = $sessionNumber ?? $regularCounter;
                    $cycleIndex = (int) floor(($regularCounter - 1) / $includedQuota) + 1;
                }

                $scheduledAt = $s->scheduled_at;
                $timeFormatted = $scheduledAt?->format('H:i');

                return [
                    'id' => $s->id,
                    'classroom_session_id' => $s->classroom_session_id,
                    'session_uuid' => $s->classroomSession?->session_id,
                    'status' => $s->classroomSession?->status ?? 'scheduled',
                    'label' => $s->label,
                    'session_date' => $s->session_date?->format('Y-m-d'),
                    'scheduled_at' => $scheduledAt?->toIso8601String(),
                    'time_formatted' => $timeFormatted ?? '18:00',
                    'month_key' => $s->month_key,
                    'session_number' => $sessionNumber,
                    'session_category' => $category,
                    'extra_price_dzd' => (float) ($s->extra_price_dzd ?? 0),
                    'cycle_index' => $cycleIndex,
                ];
            })
            ->values();

        $sessionIds = $sessions->pluck('id')->all();
        $recordsMap = [];

        if (! empty($sessionIds)) {
            // Who came and who did not, as the live class saw it; the teacher's own marks go over it.
            $seen = DB::table('session_quota_uses')
                ->join('cohort_attendance_sessions', 'cohort_attendance_sessions.classroom_session_id', '=', 'session_quota_uses.classroom_session_id')
                ->whereIn('cohort_attendance_sessions.id', $sessionIds)
                ->get(['session_quota_uses.student_id', 'session_quota_uses.absent', 'cohort_attendance_sessions.id as sheet_id']);
            foreach ($seen as $use) {
                $recordsMap["{$use->student_id}_{$use->sheet_id}"] = $use->absent ? 'A' : 'P';
            }
            $records = CohortAttendanceRecord::whereIn('attendance_session_id', $sessionIds)->get();
            foreach ($records as $rec) {
                $recordsMap["{$rec->student_id}_{$rec->attendance_session_id}"] = $rec->status;
            }
        }

        return response()->json([
            'status' => 'success',
            'data' => [
                'cohort_id' => $cohort->id,
                'cohort_name' => $cohort->name,
                'month_key' => $monthKey,
                'cohort_quota' => [
                    'included_sessions_count' => $includedQuota,
                    'extra_sessions_count' => (int) ($cohort->extra_sessions_count ?? 0),
                    'extra_sessions_is_paid' => (bool) ($cohort->extra_sessions_is_paid ?? false),
                    'extra_session_price_dzd' => (float) ($cohort->extra_session_price_dzd ?? 0),
                ],
                'students' => $members,
                'sessions' => $sessions,
                'records' => (object) $recordsMap,
            ],
        ]);
    }

    /**
     * Create a new session directly from Attendance Sheet (also registers real ClassroomSession,
     * syncs with Teacher Calendar & Student Dashboard, sorts chronologically, and sends notifications).
     */
    public function storeSession(
        int $id,
        Request $request,
        CacheManagerService $cache,
        NotificationService $notificationService
    ): JsonResponse {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $validated = $request->validate([
            'label' => ['required', 'string', 'max:120'],
            'session_date' => ['required', 'date'],
            'session_time' => ['nullable', 'regex:/^\d{2}:\d{2}$/'],
            'scheduled_at' => ['nullable', 'date'],
            'timezone_offset_minutes' => ['nullable', 'integer', 'min:-720', 'max:840'],
            'month_key' => ['nullable', 'regex:/^\d{4}-\d{2}$/'],
            'session_category' => ['nullable', 'string', 'in:regular,extra_free,extra_paid'],
            'extra_price_dzd' => ['nullable', 'numeric', 'min:0'],
            'duration_minutes' => ['nullable', 'integer', 'min:15', 'max:480'],
        ]);

        $timePart = $validated['session_time'] ?? '18:00';
        $datePart = Carbon::parse($validated['session_date'])->format('Y-m-d');
        $scheduledAt = ClassroomSession::parseClientScheduledAt(
            ! empty($validated['scheduled_at']) ? $validated['scheduled_at'] : "{$datePart} {$timePart}",
            isset($validated['timezone_offset_minutes']) ? (int) $validated['timezone_offset_minutes'] : null
        );
        $localAlgiers = $scheduledAt->copy()->timezone('Africa/Algiers');
        $monthKey = $validated['month_key'] ?? $localAlgiers->format('Y-m');

        $category = $validated['session_category'] ?? ClassroomSession::CATEGORY_REGULAR;
        $sessionNumber = ((int) $cohort->sessions()
            ->where('session_category', $category)
            ->max('session_number')) + 1;

        $cohort->assertCanSellExtraSession($category);
        $extraPrice = 0.0;
        if ($category === ClassroomSession::CATEGORY_EXTRA_PAID) {
            $extraPrice = isset($validated['extra_price_dzd'])
                ? (float) $validated['extra_price_dzd']
                : (float) ($cohort->extra_session_price_dzd ?? 0);
        }

        $classroomSession = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'session_number' => $sessionNumber,
            'session_category' => $category,
            'extra_price_dzd' => $extraPrice,
            'title' => trim($validated['label']),
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'max_participants' => $cohort->max_students,
            'settings' => [
                'allow_chat' => true,
                'mute_on_entry' => true,
                'recording_enabled' => true,
                'duration_minutes' => (int) ($validated['duration_minutes'] ?? 120),
            ],
            'scheduled_at' => $scheduledAt,
        ]);

        $attendanceSession = CohortAttendanceSession::create([
            'cohort_id' => $cohort->id,
            'classroom_session_id' => $classroomSession->id,
            'month_key' => $monthKey,
            'label' => trim($validated['label']),
            'session_number' => $sessionNumber,
            'session_category' => $category,
            'extra_price_dzd' => $extraPrice,
            'session_date' => $localAlgiers->toDateString(),
            'scheduled_at' => $scheduledAt,
        ]);

        $cache->invalidateTeacher($teacher->id);

        $categoryLabel = match ($category) {
            ClassroomSession::CATEGORY_EXTRA_FREE => 'حصة إضافية مجانية',
            ClassroomSession::CATEGORY_EXTRA_PAID => "حصة إضافية مدفوعة ({$extraPrice} دج)",
            default => "الحصة رقم {$sessionNumber}",
        };
        $formattedDate = $localAlgiers->format('Y-m-d H:i');

        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'session',
            'title' => "تمت إضافة {$categoryLabel}: {$cohort->name}",
            'body' => "تم تسجيل حصة \"{$attendanceSession->label}\" بتاريخ {$formattedDate} في سجل الحضور والرزنامة.",
            'data' => [
                'session_id' => $classroomSession->session_id,
                'cohort_id' => $cohort->id,
                'scheduled_at' => $scheduledAt->toIso8601String(),
            ],
        ]);

        $activeStudentIds = $cohort->members()
            ->where('status', 'active')
            ->pluck('student_id')
            ->unique()
            ->values();

        foreach ($activeStudentIds as $studentId) {
            $cache->invalidateStudent((int) $studentId);
            AppNotification::create([
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_LIVE_SESSION_STARTING,
                'title' => "{$categoryLabel}: {$cohort->name}",
                'body' => "أضاف الأستاذ {$teacher->name} {$categoryLabel} بعنوان \"{$attendanceSession->label}\" بتاريخ {$formattedDate}.",
                'data' => [
                    'session_id' => $classroomSession->session_id,
                    'cohort_id' => $cohort->id,
                    'session_number' => $sessionNumber,
                    'session_category' => $category,
                    'extra_price_dzd' => $extraPrice,
                    'scheduled_at' => $scheduledAt->toIso8601String(),
                ],
            ]);
        }

        if ($scheduledAt->isFuture() && $scheduledAt->lte(now()->addHours(24))) {
            $notificationService->dispatchUpcomingSessionReminders();
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تمت إضافة الحصة وترتيبها زمنياً وإرسال الإشعارات بنجاح',
            'data' => [
                'id' => $attendanceSession->id,
                'classroom_session_id' => $classroomSession->id,
                'session_uuid' => $classroomSession->session_id,
                'label' => $attendanceSession->label,
                'session_date' => $attendanceSession->session_date?->format('Y-m-d'),
                'scheduled_at' => $scheduledAt->toIso8601String(),
                'time_formatted' => $localAlgiers->format('H:i'),
                'month_key' => $attendanceSession->month_key,
                'session_number' => $sessionNumber,
                'session_category' => $category,
                'extra_price_dzd' => $extraPrice,
            ],
        ], 201);
    }

    /**
     * Delete an attendance session column (and cancel its linked scheduled ClassroomSession if still scheduled).
     */
    public function destroySession(int $id, int $sessionId, Request $request, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $session = CohortAttendanceSession::where('cohort_id', $cohort->id)
            ->findOrFail($sessionId);

        if ($session->classroom_session_id) {
            $linked = ClassroomSession::where('id', $session->classroom_session_id)
                ->where('cohort_id', $cohort->id)
                ->where('status', ClassroomSession::STATUS_SCHEDULED)
                ->first();
            if ($linked && app(ExtraSessionService::class)->hasPayments($linked)) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'دفع تلاميذ ثمن هذه الحصة أو أرسلوا وصولاتهم، فلا يمكن حذفها. غيّر موعدها، أو اتصل بالإدارة لإرجاع المال.',
                ], 422);
            }
            if ($linked) {
                // Model update (not a bulk query) so the cancellation retires old notices, then announce it.
                $linked->update(['status' => ClassroomSession::STATUS_CANCELLED]);
                app(NotificationService::class)->notifySessionCancelled($linked, $teacher->name, null, $cohort->name);
            }
        }

        $session->delete();

        $cache->invalidateTeacher($teacher->id);
        foreach ($cohort->members()->where('status', 'active')->pluck('student_id') as $studentId) {
            $cache->invalidateStudent((int) $studentId);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم حذف الحصة بنجاح',
        ]);
    }

    /**
     * Save batch attendance status updates ('P', 'L', 'A', 'E').
     */
    public function saveRecords(int $id, Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $validated = $request->validate([
            'records' => ['required', 'array', 'min:1'],
            'records.*.session_id' => ['required', 'integer'],
            'records.*.student_id' => ['required', 'integer'],
            'records.*.status' => ['required', 'in:P,L,A,E'],
        ]);

        $validSessionIds = CohortAttendanceSession::where('cohort_id', $cohort->id)
            ->pluck('id')
            ->all();

        $validStudentIds = $cohort->members()
            ->where('status', 'active')
            ->pluck('student_id')
            ->all();

        foreach ($validated['records'] as $item) {
            if (
                ! in_array((int) $item['session_id'], $validSessionIds, true) ||
                ! in_array((int) $item['student_id'], $validStudentIds, true)
            ) {
                continue;
            }

            CohortAttendanceRecord::updateOrCreate(
                [
                    'attendance_session_id' => (int) $item['session_id'],
                    'student_id' => (int) $item['student_id'],
                ],
                [
                    'status' => $item['status'],
                ]
            );
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم حفظ سجل الحضور بنجاح',
        ]);
    }
}
