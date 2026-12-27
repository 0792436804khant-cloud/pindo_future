<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Http\Requests\Teacher\CreateSessionRequest;
use App\Http\Resources\ClassroomSessionResource;
use App\Models\ClassroomSession;
use App\Services\NotificationService;
use App\Models\CohortAttendanceSession;
use App\Models\CohortMember;
use App\Models\CourseLesson;
use App\Services\CacheManagerService;
use App\Services\Cohorts\ExtraSessionService;
use App\Services\CohortSessionSyncService;
use App\Services\Streaming\MediaServerAllocator;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class SessionController extends Controller
{
    /**
     * List all classroom sessions for the authenticated teacher.
     */
    public function index(Request $request): JsonResponse
    {
        $status = $request->query('status');

        $sessions = $request->user()->classroomSessions()
            ->when($status, fn ($q) => $q->where('status', $status))
            ->orderByDesc('created_at')
            ->paginate($request->query('per_page', 15));

        return response()->json([
            'status' => 'success',
            'data' => ClassroomSessionResource::collection($sessions),
            'meta' => [
                'current_page' => $sessions->currentPage(),
                'last_page' => $sessions->lastPage(),
                'total' => $sessions->total(),
            ],
        ]);
    }

    /**
     * Create a new dynamic classroom session bound to a Session ID.
     */
    public function store(CreateSessionRequest $request): JsonResponse
    {
        $validated = $request->validated();
        $teacher = $request->user();

        $scheduledAt = ! empty($validated['scheduled_at'])
            ? ClassroomSession::parseClientScheduledAt(
                $validated['scheduled_at'],
                isset($validated['timezone_offset_minutes']) ? (int) $validated['timezone_offset_minutes'] : null
            )
            : now()->utc();

        $session = $teacher->classroomSessions()->create([
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'max_participants' => $validated['max_participants'] ?? 30000,
            'settings' => $validated['settings'] ?? [
                'allow_chat' => true,
                'mute_on_entry' => true,
                'recording_enabled' => false,
            ],
            'scheduled_at' => $scheduledAt,
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'Classroom session created successfully.',
            'session' => new ClassroomSessionResource($session->load('teacher')),
        ], 201);
    }

    /**
     * View a specific session.
     */
    public function show(Request $request, string $sessionId): JsonResponse
    {
        $session = $request->user()->classroomSessions()
            ->bySessionId($sessionId)
            ->first();

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Session '{$sessionId}' was not found or does not belong to your account.",
            ], 404);
        }

        return response()->json([
            'status' => 'success',
            'session' => new ClassroomSessionResource($session->load('teacher')),
        ]);
    }

    private function findOwnedSession($teacher, string $sessionId): ?ClassroomSession
    {
        return $teacher->classroomSessions()
            ->where(function ($query) use ($sessionId) {
                $query->where('session_id', $sessionId);
                if (ctype_digit($sessionId)) {
                    $query->orWhere('id', (int) $sessionId);
                }
            })
            ->first();
    }

    /**
     * Transition session to active (live).
     */
    public function start(Request $request, string $sessionId, MediaServerAllocator $mediaServers): JsonResponse
    {
        $session = $this->findOwnedSession($request->user(), $sessionId);

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Session '{$sessionId}' not found.",
            ], 404);
        }

        if ($session->isEnded()) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cannot restart a classroom session that has already ended.',
            ], 422);
        }

        $window = $session->getBroadcastWindow();
        if ($window['state'] === 'too_early') {
            $opensAt = $window['opens_at'];
            $scheduledStr = $window['scheduled_at']->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i');

            return response()->json([
                'status' => 'error',
                'window_state' => 'too_early',
                'opens_at' => $opensAt->toIso8601String(),
                'scheduled_at' => $window['scheduled_at']->toIso8601String(),
                'message' => "لا يمكن بدء البث المباشر قبل الموعد المحدد في البرنامج ({$scheduledStr}). تُفتح القاعة قبل 15 دقيقة من الموعد.",
            ], 422);
        }

        if ($window['state'] === 'expired') {
            return response()->json([
                'status' => 'error',
                'window_state' => 'expired',
                'message' => 'انتهت الفترة الزمنية المحددة لهذه الحصة في البرنامج. يرجى تعديل موعدها أو برمجة حصة جديدة.',
            ], 422);
        }

        $session->start();
        $mediaServers->assign($session);
        $session->invalidateRelatedCaches();

        // Dispatch asynchronous broadcast job to background queue workers
        \App\Jobs\BroadcastLiveSessionJob::dispatch($session);

        return response()->json([
            'status' => 'success',
            'message' => "Classroom session '{$sessionId}' is now LIVE.",
            'session' => new ClassroomSessionResource($session->fresh()->load('teacher')),
        ]);
    }

    /**
     * Update an existing scheduled/active classroom session (time, title, duration, cohort, audio/recording settings).
     */
    public function update(Request $request, string $sessionId, CacheManagerService $cache, CohortSessionSyncService $syncService): JsonResponse
    {
        $teacher = $request->user();
        $session = $this->findOwnedSession($teacher, $sessionId);

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Session '{$sessionId}' not found.",
            ], 404);
        }

        if ($session->isEnded()) {
            return response()->json([
                'status' => 'error',
                'message' => 'لا يمكن تعديل حصة منتهية.',
            ], 422);
        }

        $validated = $request->validate([
            'title' => ['sometimes', 'required', 'string', 'max:255'],
            'description' => ['nullable', 'string', 'max:2000'],
            'cohort_id' => ['sometimes', 'nullable', 'integer'],
            'scheduled_at' => ['sometimes', 'required', 'date'],
            'timezone_offset_minutes' => ['nullable', 'integer', 'min:-720', 'max:840'],
            'duration_minutes' => ['sometimes', 'integer', 'min:15', 'max:480'],
            'allow_chat' => ['sometimes', 'boolean'],
            'record_session' => ['sometimes', 'boolean'],
            'mute_on_entry' => ['sometimes', 'boolean'],
            'session_number' => ['nullable', 'integer', 'min:1', 'max:500'],
            'session_category' => ['sometimes', 'string', 'in:regular,extra_free,extra_paid'],
            'extra_price_dzd' => ['nullable', 'numeric', 'min:0'],
        ]);

        $oldCohort = $session->cohort;
        $targetCohort = $oldCohort;
        $previousScheduledAt = $session->scheduled_at?->copy();

        if (array_key_exists('cohort_id', $validated) && $validated['cohort_id'] !== null) {
            $targetCohort = $teacher->cohorts()->find($validated['cohort_id']);
            if (! $targetCohort) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'الفوج المحدد غير موجود أو لا يتبع حسابك.',
                ], 422);
            }
        }

        $tzOffset = isset($validated['timezone_offset_minutes'])
            ? (int) $validated['timezone_offset_minutes']
            : null;
        $scheduledAt = array_key_exists('scheduled_at', $validated)
            ? ClassroomSession::parseClientScheduledAt($validated['scheduled_at'], $tzOffset)
            : ($session->scheduled_at ?? now()->utc());

        $currentSettings = is_array($session->settings) ? $session->settings : [];
        $updatedSettings = array_merge($currentSettings, [
            'allow_chat' => $validated['allow_chat'] ?? ($currentSettings['allow_chat'] ?? true),
            'mute_on_entry' => $validated['mute_on_entry'] ?? ($currentSettings['mute_on_entry'] ?? true),
            'recording_enabled' => $validated['record_session'] ?? ($currentSettings['recording_enabled'] ?? false),
            'duration_minutes' => isset($validated['duration_minutes'])
                ? (int) $validated['duration_minutes']
                : ($currentSettings['duration_minutes'] ?? 120),
        ]);

        $newCategory = $validated['session_category'] ?? ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR);
        if (array_key_exists('session_category', $validated)) {
            ($targetCohort ?? $session->cohort)?->assertCanSellExtraSession($newCategory);
        }
        $newExtraPrice = $session->extra_price_dzd ?? 0.0;
        if ($newCategory === ClassroomSession::CATEGORY_EXTRA_PAID) {
            $newExtraPrice = array_key_exists('extra_price_dzd', $validated)
                ? (float) ($validated['extra_price_dzd'] ?? 0)
                : (float) ($newExtraPrice ?: ($targetCohort?->extra_session_price_dzd ?? 0));
        } elseif (array_key_exists('session_category', $validated)) {
            $newExtraPrice = 0.0;
        }

        DB::transaction(function () use ($session, $validated, $targetCohort, $scheduledAt, $updatedSettings, $newCategory, $newExtraPrice) {
            $session->update([
                'title' => $validated['title'] ?? $session->title,
                'description' => array_key_exists('description', $validated) ? $validated['description'] : $session->description,
                'cohort_id' => $targetCohort?->id ?? $session->cohort_id,
                'max_participants' => $targetCohort?->max_students ?? $session->max_participants,
                'scheduled_at' => $scheduledAt,
                'settings' => $updatedSettings,
                'session_number' => array_key_exists('session_number', $validated) && $validated['session_number'] !== null
                    ? (int) $validated['session_number']
                    : $session->session_number,
                'session_category' => $newCategory,
                'extra_price_dzd' => $newExtraPrice,
            ]);

            // Reset premature active status if teacher rescheduled the session to the future
            $session->normalizePrematureActiveState();

            $localAlgiers = $scheduledAt->copy()->timezone('Africa/Algiers');
            CohortAttendanceSession::where('classroom_session_id', $session->id)->update([
                'cohort_id' => $targetCohort?->id ?? $session->cohort_id,
                'label' => $session->title,
                'session_date' => $localAlgiers->toDateString(),
                'scheduled_at' => $scheduledAt,
                'month_key' => $localAlgiers->format('Y-m'),
                'session_number' => $session->session_number,
                'session_category' => $newCategory,
                'extra_price_dzd' => $newExtraPrice,
            ]);
        });

        $session->refresh();

        if ($oldCohort && (! $targetCohort || $oldCohort->id !== $targetCohort->id)) {
            $syncService->syncCohortSessions($oldCohort);
            foreach ($oldCohort->members()->where('status', 'active')->pluck('student_id') as $oldStudentId) {
                $cache->invalidateStudent((int) $oldStudentId);
            }
        }

        if ($targetCohort) {
            $syncService->syncCohortSessions($targetCohort);
        }

        // Only a real change of time (or of cohort) is worth a notification. It replaces every older
        // notice about this session so nobody keeps a reminder with the previous time.
        $timeChanged = ! $previousScheduledAt || ! $previousScheduledAt->equalTo($session->scheduled_at);
        $cohortChanged = $oldCohort?->id !== $targetCohort?->id;
        if (($timeChanged || $cohortChanged) && ! $session->isEnded()) {
            app(NotificationService::class)->notifySessionRescheduled($session, $teacher->name, $targetCohort?->name);
        }

        $session->invalidateRelatedCaches();

        return response()->json([
            'status' => 'success',
            'message' => 'تم تحديث تفاصيل وموعد الحصة بنجاح',
            'data' => $session->fresh(),
            'session' => new ClassroomSessionResource($session->fresh()->load('teacher')),
        ]);
    }

    /**
     * Delete a scheduled or unrecorded classroom session completely.
     */
    public function destroy(Request $request, string $sessionId, CacheManagerService $cache, CohortSessionSyncService $syncService): JsonResponse
    {
        $teacher = $request->user();
        $session = $this->findOwnedSession($teacher, $sessionId);

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Session '{$sessionId}' not found.",
            ], 404);
        }

        if ($session->recordings()->exists()) {
            return response()->json([
                'status' => 'error',
                'message' => 'لا يمكن حذف حصة تحتوي على تسجيل محفوظ في المكتبة، يمكنك تعديل بياناتها فقط.',
            ], 422);
        }

        if (app(ExtraSessionService::class)->hasPayments($session)) {
            return response()->json([
                'status' => 'error',
                'message' => 'دفع تلاميذ ثمن هذه الحصة أو أرسلوا وصولاتهم، فلا يمكن حذفها. غيّر موعدها، أو اتصل بالإدارة لإرجاع المال.',
            ], 422);
        }

        $cohort = $session->cohort;
        $wasEnded = $session->isEnded();
        $notifications = app(NotificationService::class);
        // Resolve recipients before the row (and its lesson link) disappears.
        $audience = $notifications->sessionAudience($session);
        $studentIds = $audience['students'];
        $sessionSnapshot = $session->replicate();
        $sessionSnapshot->session_id = $session->session_id;

        DB::transaction(function () use ($session) {
            CohortAttendanceSession::where('classroom_session_id', $session->id)->delete();
            CourseLesson::where('classroom_session_id', $session->id)->update(['classroom_session_id' => null]);
            $session->attendances()->delete();
            $session->messages()->delete();
            $session->delete();
        });

        if ($cohort) {
            $syncService->syncCohortSessions($cohort);
        }
        if (! $wasEnded) {
            $notifications->notifySessionCancelled($sessionSnapshot, $teacher->name, $audience, $cohort?->name);
        }

        $cache->invalidateTeacher((int) $teacher->id);
        foreach ($studentIds as $studentId) {
            $cache->invalidateStudent((int) $studentId);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم حذف الحصة من البرنامج وسجل الحضور بنجاح',
        ]);
    }

    /**
     * End an active classroom session.
     */
    public function end(Request $request, string $sessionId): JsonResponse
    {
        $session = $this->findOwnedSession($request->user(), $sessionId);

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Session '{$sessionId}' not found.",
            ], 404);
        }

        if ($session->isEnded()) {
            return response()->json([
                'status' => 'notice',
                'message' => 'Session has already been marked as ended.',
                'session' => new ClassroomSessionResource($session),
            ]);
        }

        $session->end();
        $session->invalidateRelatedCaches();

        return response()->json([
            'status' => 'success',
            'message' => "Classroom session '{$sessionId}' has been ended.",
            'session' => new ClassroomSessionResource($session->fresh()->load('teacher')),
        ]);
    }
}
