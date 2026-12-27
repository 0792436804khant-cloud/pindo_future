<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortJoinRequest;
use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\CacheManagerService;
use App\Services\Cohorts\CohortCreationService;
use App\Services\Cohorts\CohortInvitationService;
use App\Services\Cohorts\FreeCohortService;
use App\Support\CohortOffers;
use App\Support\TeachingTracks;
use App\Services\CohortSessionSyncService;
use App\Services\NotificationService;
use Carbon\Carbon;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;

class CohortController extends Controller
{
    /**
     * List all study cohorts for the authenticated teacher.
     */
    public function index(Request $request, FreeCohortService $free): JsonResponse
    {
        $teacher = $request->user();

        $cohorts = $teacher->cohorts()
            ->withCount(['members as active_students_count' => fn ($q) => $q->where('status', 'active')])
            ->withCount('sessions')
            ->withCount(['joinRequests as waiting_requests' => fn ($q) => $q->where('status', CohortJoinRequest::PENDING)])
            ->with('freeAgreement')
            ->orderByDesc('created_at')
            ->get()
            ->append('offers')
            ->each(fn (StudyCohort $c) => $c->setAttribute('free_review', $free->state($c))->makeHidden('freeAgreement'));

        return response()->json([
            'status' => 'success',
            'data' => $cohorts,
        ]);
    }

    /**
     * Create a new study cohort (فوج تعليمي).
     */
    public function store(Request $request, CohortCreationService $cohorts, FreeCohortService $free): JsonResponse
    {
        $validated = $request->validate(CohortCreationService::rules());

        $cohort = $cohorts->create($request->user(), $validated);

        return response()->json([
            'status' => 'success',
            'message' => $cohort->isFree()
                ? 'أُنشئ الفوج المجاني، وأرسلناه إلى الإدارة. يُفتح للتلاميذ بعد موافقتها.'
                : 'تم إنشاء الفوج التعليمي بنجاح',
            'data' => $cohort->setAttribute('free_review', $free->state($cohort)),
        ], 201);
    }

    /**
     * Display the specified cohort.
     */
    public function show(int $id, Request $request): JsonResponse
    {
        $teacher = $request->user();

        $cohort = $teacher->cohorts()
            ->with(['members.student:id,name,student_id,wilaya,stream', 'sessions' => fn ($q) => $q->orderByDesc('scheduled_at')])
            ->findOrFail($id);

        return response()->json([
            'status' => 'success',
            'data' => $cohort,
        ]);
    }

    /**
     * Update cohort information.
     */
    public function update(int $id, Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $validated = $request->validate([
            'name' => ['sometimes', 'string', 'max:255'],
            'subject' => ['sometimes', 'string', 'max:180'],
            'academic_level' => ['sometimes', 'string', 'max:100'],
            'stream' => ['nullable', 'string', 'max:180'],
            'max_students' => ['sometimes', 'integer', 'min:1', 'max:5000'],
            'monthly_price' => ['sometimes', 'numeric', 'min:0'],
            'live_sessions_price' => ['sometimes', 'numeric', 'min:0'],
            'library_price' => ['sometimes', 'numeric', 'min:0'],
            'bundle_price' => ['sometimes', 'numeric', 'min:0'],
            'include_library' => ['sometimes', 'boolean'],
            'included_sessions_count' => ['sometimes', 'integer', 'min:1', 'max:100'],
            'extra_sessions_count' => ['sometimes', 'integer', 'min:0', 'max:50'],
            'extra_sessions_is_paid' => ['sometimes', 'boolean'],
            'extra_session_price_dzd' => ['sometimes', 'numeric', 'min:0'],
            'schedule' => ['nullable', 'array'],
            'is_active' => ['sometimes', 'boolean'],
            'description' => ['nullable', 'string'],
        ] + CohortOffers::rules() + array_map(
            fn (array $rules) => array_map(fn ($r) => $r === 'nullable' ? 'sometimes' : $r, $rules),
            TeachingTracks::rules()
        ));

        // An institution's cohort: its prices, size and track are managed by the institution.
        if ($cohort->belongsToInstitution()) {
            $blocked = array_intersect(array_keys($validated), CohortCreationService::INSTITUTION_MANAGED_FIELDS);
            if ($blocked !== []) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'أسعار هذا الفوج وحجمه ومستواه تديرها المؤسسة التابع لها.',
                ], 403);
            }
        } elseif (array_key_exists('track', $validated)) {
            $validated = array_merge($validated, CohortCreationService::trackColumns($validated + $cohort->only(['language', 'cefr_level', 'field', 'level_label'])));
        }

        CohortOffers::fill($cohort, $validated)->save();
        app(CacheManagerService::class)->invalidateTeacher($teacher->id);

        return response()->json([
            'status' => 'success',
            'message' => 'تم تحديث بيانات الفوج بنجاح',
            'data' => $cohort,
        ]);
    }

    /**
     * Delete cohort.
     */
    public function destroy(int $id, Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        if ($cohort->belongsToInstitution()) {
            return response()->json([
                'status' => 'error',
                'message' => 'هذا الفوج تابع لمؤسسة، وحذفه من صلاحيات المؤسسة.',
            ], 403);
        }

        $cohort->delete();
        app(CacheManagerService::class)->invalidateTeacher($teacher->id);

        return response()->json([
            'status' => 'success',
            'message' => 'تم حذف الفوج التعليمي بنجاح',
        ]);
    }

    /**
     * List students in a cohort.
     */
    public function members(int $id, Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $members = $cohort->members()
            ->with('student:id,name,student_id,wilaya,stream')
            ->orderByDesc('joined_at')
            ->get();

        return response()->json([
            'status' => 'success',
            'data' => $members,
        ]);
    }

    /**
     * Teacher adds a student by exact e-mail or student number. A free cohort opens at once; in a
     * paid one the student is invited, and enters after their receipt is approved.
     */
    public function addMember(int $id, Request $request, CohortInvitationService $invitations): JsonResponse
    {
        $cohort = $request->user()->cohorts()->findOrFail($id);
        $validated = $request->validate([
            'student_identifier' => ['required', 'string', 'max:255'],
        ]);

        $student = User::findStudentByEmailOrNumber($validated['student_identifier']);
        if (! $student) {
            return response()->json([
                'status' => 'error',
                'message' => 'لم يتم العثور على تلميذ بهذا البريد أو رقم التلميذ (STU_...). تأكد من كتابته كاملاً.',
            ], 404);
        }

        $member = $invitations->add($cohort, $student);

        return response()->json([
            'status' => 'success',
            'message' => $member->status === 'active'
                ? 'تمت إضافة التلميذ إلى الفوج بنجاح'
                : 'أرسلنا دعوة إلى التلميذ. يدخل الفوج بعد دفع الاشتراك وقبول وصله.',
            'data' => $member->load('student:id,name,student_id'),
        ], 201);
    }

    /**
     * Teacher removes student from cohort.
     */
    public function removeMember(int $id, int $studentId, Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $deleted = $cohort->members()->where('student_id', $studentId)->delete();

        if (! $deleted) {
            return response()->json([
                'status' => 'error',
                'message' => 'التلميذ غير موجود في هذا الفوج',
            ], 404);
        }

        $cohort->recalculateEnrolledCount();

        return response()->json([
            'status' => 'success',
            'message' => 'تم حذف التلميذ من الفوج',
        ]);
    }

    /**
     * Schedule a live classroom session bound to this specific cohort.
     */
    public function createSession(int $id, Request $request, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $cohort = $teacher->cohorts()->findOrFail($id);

        $validated = $request->validate([
            'title' => ['required', 'string', 'max:255'],
            'description' => ['nullable', 'string'],
            'scheduled_at' => ['nullable', 'date'],
            'timezone_offset_minutes' => ['nullable', 'integer', 'min:-720', 'max:840'],
            'settings' => ['nullable', 'array'],
            'duration_minutes' => ['nullable', 'integer', 'min:15', 'max:480'],
            'allow_chat' => ['nullable', 'boolean'],
            'record_session' => ['nullable', 'boolean'],
            'mute_on_entry' => ['nullable', 'boolean'],
            'session_number' => ['nullable', 'integer', 'min:1', 'max:500'],
            'session_category' => ['nullable', 'string', 'in:regular,extra_free,extra_paid'],
            'extra_price_dzd' => ['nullable', 'numeric', 'min:0'],
        ]);

        $scheduledAt = ! empty($validated['scheduled_at'])
            ? ClassroomSession::parseClientScheduledAt(
                $validated['scheduled_at'],
                isset($validated['timezone_offset_minutes']) ? (int) $validated['timezone_offset_minutes'] : null
            )
            : now()->utc();

        $sessionCategory = $validated['session_category'] ?? ClassroomSession::CATEGORY_REGULAR;
        $sessionNumber = $validated['session_number']
            ?? ((int) $cohort->sessions()
                ->where('session_category', $sessionCategory)
                ->max('session_number')) + 1;
        $cohort->assertCanSellExtraSession($sessionCategory);
        $extraPrice = 0.0;
        if ($sessionCategory === ClassroomSession::CATEGORY_EXTRA_PAID) {
            $extraPrice = isset($validated['extra_price_dzd'])
                ? (float) $validated['extra_price_dzd']
                : (float) ($cohort->extra_session_price_dzd ?? 0);
        }

        $settings = array_merge([
            'allow_chat' => $validated['allow_chat'] ?? true,
            'mute_on_entry' => $validated['mute_on_entry'] ?? true,
            'recording_enabled' => $validated['record_session'] ?? false,
            'duration_minutes' => (int) ($validated['duration_minutes'] ?? 120),
        ], $validated['settings'] ?? []);

        $session = ClassroomSession::create([
            'user_id' => $teacher->id,
            'cohort_id' => $cohort->id,
            'session_number' => $sessionNumber,
            'session_category' => $sessionCategory,
            'extra_price_dzd' => $extraPrice,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'status' => ClassroomSession::STATUS_SCHEDULED,
            'max_participants' => $cohort->max_students,
            'settings' => $settings,
            'scheduled_at' => $scheduledAt,
        ]);

        app(CohortSessionSyncService::class)->syncCohortSessions($cohort);

        $cache->invalidateTeacher($teacher->id);

        $activeStudentIds = $cohort->members()
            ->where('status', 'active')
            ->pluck('student_id')
            ->unique()
            ->values();

        $categoryLabel = match ($sessionCategory) {
            ClassroomSession::CATEGORY_EXTRA_FREE => 'حصة إضافية مجانية',
            ClassroomSession::CATEGORY_EXTRA_PAID => "حصة إضافية مدفوعة ({$extraPrice} دج)",
            default => "الحصة رقم {$sessionNumber}",
        };
        $formattedDate = $scheduledAt->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i');

        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'session',
            'title' => "تمت جدولة {$categoryLabel}: {$cohort->name}",
            'body' => "تم إدراج حصة \"{$session->title}\" بتاريخ {$formattedDate} وربطها بالرزنامة وسجل الحضور.",
            'data' => [
                'session_id' => $session->session_id,
                'cohort_id' => $cohort->id,
                'session_number' => $sessionNumber,
                'session_category' => $sessionCategory,
                'scheduled_at' => $scheduledAt->toIso8601String(),
            ],
        ]);

        foreach ($activeStudentIds as $studentId) {
            $cache->invalidateStudent((int) $studentId);
            AppNotification::create([
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_LIVE_SESSION_STARTING,
                'title' => "{$categoryLabel}: {$cohort->name}",
                'body' => "قام الأستاذ {$teacher->name} ببرمجة {$categoryLabel} بعنوان \"{$session->title}\" بتاريخ {$formattedDate}.",
                'data' => [
                    'session_id' => $session->session_id,
                    'cohort_id' => $cohort->id,
                    'session_number' => $sessionNumber,
                    'session_category' => $sessionCategory,
                    'extra_price_dzd' => $extraPrice,
                    'scheduled_at' => $scheduledAt->toIso8601String(),
                ],
            ]);
        }

        if ($scheduledAt->isFuture() && $scheduledAt->lte(now()->addHours(24))) {
            app(NotificationService::class)->dispatchUpcomingSessionReminders();
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تمت جدولة الحصة المباشرة للفوج بنجاح',
            'data' => $session,
            'notified_students_count' => $activeStudentIds->count(),
        ], 201);
    }
}
