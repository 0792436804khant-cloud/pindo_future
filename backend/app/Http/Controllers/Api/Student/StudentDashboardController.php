<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\Order;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use Carbon\Carbon;
use App\Services\Cohorts\ExtraSessionService;
use App\Services\Profiles\StudentPhotoService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class StudentDashboardController extends Controller
{
    /** How long an ended subscription stays in the app with its renewal button. */
    private const ENDED_SHOWN_DAYS = 90;

    /**
     * Retrieve complete unified student dashboard payload.
     * Aligns with Pindo Future Student Module Specification.
     */
    public function index(Request $request): JsonResponse
    {
        $user = $request->user();

        $cacheKey = "student:dashboard:{$user->id}";
        $buildPayload = function () use ($user) {
                $now = Carbon::now();

                // 1. Active Cohort Memberships & Real Credit Ledger Balance
                $activeMemberships = CohortMember::where('student_id', $user->id)
                    ->active()
                    ->with([
                        'cohort:id,teacher_id,name,subject,academic_level,stream,included_sessions_count,extra_sessions_count,extra_sessions_is_paid,extra_session_price_dzd,monthly_price,sells_live,live_sessions_price,sells_library,library_price,sells_bundle,bundle_price,include_library,is_active,free_status,free_until',
                        'cohort.teacher:id,name',
                    ])
                    ->get(['id', 'cohort_id', 'ends_at', 'live_access', 'library_access', 'library_access_since', 'library_ends_at', 'package_type', 'joined_at', 'created_at', 'sessions_quota', 'sessions_attended', 'sessions_absent']);
                $cohortIds = $activeMemberships->pluck('cohort_id')->toArray();
                $activeCohortsCount = count($cohortIds);
                $remainingCredits = CreditLedger::getStudentBalance($user->id);

                $sessionsQuotaTotal = (int) $activeMemberships
                    ->where('live_access', true)
                    ->sum(fn ($m) => $m->shownQuota());
                $sessionsAttendedTotal = (int) $activeMemberships
                    ->where('live_access', true)
                    ->sum(fn ($m) => (int) ($m->sessions_attended ?? 0));
                $remainingCohortSessions = (int) $activeMemberships
                    ->where('live_access', true)
                    ->sum(fn ($m) => $m->remainingSessions());

                if (!empty($cohortIds)) {
                    ClassroomSession::whereIn('cohort_id', $cohortIds)
                        ->where('status', ClassroomSession::STATUS_ACTIVE)
                        ->get()
                        ->each(fn (ClassroomSession $s) => $s->normalizePrematureActiveState($now));
                }

                // 2. Non-expired Upcoming or Active Classroom Sessions in Student's Enrolled Cohorts
                $upcomingCohortSessions = !empty($cohortIds)
                    ? ClassroomSession::sortUpcomingCollection(
                        ClassroomSession::with(['teacher:id,name', 'cohort:id,name,stream,subject'])
                            ->whereIn('cohort_id', $cohortIds)
                            ->whereIn('status', [ClassroomSession::STATUS_ACTIVE, ClassroomSession::STATUS_SCHEDULED])
                            ->orderBy('scheduled_at', 'asc')
                            ->get(),
                        $now
                    )
                    : collect();

                $nextSession = $upcomingCohortSessions->first();
                $extraPayments = app(ExtraSessionService::class)->paymentsOf($user->id, $upcomingCohortSessions
                    ->where('session_category', ClassroomSession::CATEGORY_EXTRA_PAID)->pluck('id'));

                $formatSessionPayload = function (ClassroomSession $session) use ($now, $activeMemberships, $remainingCredits, $extraPayments): array {
                    $isLive = $session->isEffectivelyLive($now);
                    $scheduledAt = $session->scheduled_at ? Carbon::parse($session->scheduled_at) : null;
                    $minutesRemaining = $scheduledAt ? $now->diffInMinutes($scheduledAt, false) : 0;

                    $statusLabel = 'scheduled';
                    if ($isLive) {
                        $statusLabel = 'live';
                    } elseif ($scheduledAt && $minutesRemaining < 0 && abs($minutesRemaining) > 15) {
                        $statusLabel = 'delayed';
                    } elseif ($scheduledAt && $minutesRemaining <= 30 && $minutesRemaining >= 0) {
                        $statusLabel = 'imminent';
                    }

                    $membershipForCohort = $activeMemberships->firstWhere('cohort_id', $session->cohort_id);
                    $cohortQuota = $membershipForCohort?->shownQuota() ?? 8;
                    $cohortAttended = (int) ($membershipForCohort?->sessions_attended ?? 0);

                    return [
                        'id' => $session->id,
                        'session_id' => $session->session_id,
                        'cohort_id' => $session->cohort_id,
                        'title' => $session->title,
                        'subject' => $session->cohort?->subject ?? 'مادة دراسية',
                        'teacher_name' => $session->teacher?->name ?? 'الأستاذ',
                        'cohort_name' => $session->cohort?->name ?? 'فوج عام',
                        'scheduled_at' => $scheduledAt?->toIso8601String() ?? '',
                        'duration_minutes' => $session->getDurationMinutes(),
                        'status' => $statusLabel,
                        'is_live' => $isLive,
                        'minutes_remaining' => (int) $minutesRemaining,
                        'sessions_attended' => $cohortAttended,
                        'sessions_quota' => $cohortQuota,
                        'has_remaining_sessions' => ($cohortQuota - $cohortAttended) > 0 || $remainingCredits > 0,
                        'session_category' => $session->session_category ?? ClassroomSession::CATEGORY_REGULAR,
                        'extra_price_dzd' => (float) ($session->extra_price_dzd ?? 0),
                        // null: nothing sent yet, 'pending': receipt under review, 'completed': paid.
                        'extra_payment_status' => $extraPayments->get($session->id),
                    ];
                };

                $nextSessionData = $nextSession ? $formatSessionPayload($nextSession) : null;

                // 3. Upcoming Schedule (active window + next 31 days across enrolled cohorts, excluding expired/ended)
                $scheduleStart = $now->copy()->subHours(12);
                $scheduleEnd = $now->copy()->addDays(31)->endOfDay();
                $todaySchedule = $upcomingCohortSessions
                    ->filter(fn (ClassroomSession $s) => ! $s->scheduled_at || $s->scheduled_at->between($scheduleStart, $scheduleEnd))
                    ->sortBy('scheduled_at')
                    ->values()
                    ->map(function (ClassroomSession $s) use ($now) {
                        return [
                            'session_id' => $s->session_id,
                            'cohort_id' => $s->cohort_id,
                            'cohort_name' => $s->cohort?->name ?? 'فوج عام',
                            'scheduled_at' => $s->scheduled_at?->toIso8601String(),
                            'time' => $s->scheduled_at?->copy()->timezone('Africa/Algiers')->format('H:i') ?? '00:00',
                            'duration_minutes' => $s->getDurationMinutes(),
                            'subject' => $s->cohort?->subject ?? 'مادة تعليمية',
                            'teacher' => $s->teacher?->name ?? 'الأستاذ',
                            'topic' => $s->title,
                            'status' => $s->isEffectivelyLive($now) ? 'live' : 'scheduled',
                            'is_live' => $s->isEffectivelyLive($now),
                        ];
                    })->toArray();

                // What renewing costs today; null when there is nothing to pay or the cohort is closed.
                $renewal = fn (StudyCohort $cohort): ?array => $cohort->is_active && ! $cohort->isFree() ? [
                        'offers' => $cohort->offers(),
                        'sells_live' => $cohort->sells_live,
                        'sells_library' => $cohort->sells_library,
                        'sells_bundle' => $cohort->sells_bundle,
                        // Read by app versions from before separate offers.
                        'live_price' => (int) round((float) $cohort->live_sessions_price),
                        'library_price' => (int) round((float) $cohort->library_price),
                        'bundle_price' => (int) round((float) $cohort->bundle_price),
                        'include_library' => (bool) $cohort->include_library,
                        'included_sessions_count' => (int) ($cohort->included_sessions_count ?? 8),
                        'extra_sessions_count' => (int) ($cohort->extra_sessions_count ?? 0),
                        'extra_sessions_is_paid' => (bool) $cohort->extra_sessions_is_paid,
                        'extra_session_price' => (int) round((float) $cohort->extra_session_price_dzd),
                ] : null;

                $receiptsUnderReview = Order::where('user_id', $user->id)
                    ->whereNotNull('cohort_id')
                    ->whereNull('classroom_session_id')
                    ->where('status', Order::STATUS_PENDING)
                    ->pluck('cohort_id');

                $enrolledCohorts = $activeMemberships
                    ->filter(fn ($m) => $m->cohort !== null)
                    ->map(function ($m) use ($upcomingCohortSessions, $formatSessionPayload, $remainingCredits, $renewal, $receiptsUnderReview) {
                        $cohort = $m->cohort->asSeenByStudents();
                        $quota = $m->shownQuota($cohort->sessionsPerCycle());
                        $attended = (int) ($m->sessions_attended ?? 0);
                        $cohortSessionsList = $upcomingCohortSessions
                            ->where('cohort_id', $cohort->id)
                            ->values();
                        $cohortNext = $cohortSessionsList->first();

                        return [
                            'cohort_id' => $cohort->id,
                            'cohort_name' => $cohort->name ?? 'فوج دراسي',
                            'subject' => $cohort->subject ?? 'مادة دراسية',
                            'teacher_name' => $cohort->teacher?->name ?? 'الأستاذ',
                            'sessions_quota' => $quota,
                            // Classes used up, also those the student missed.
                            'sessions_attended' => $attended,
                            'sessions_absent' => (int) $m->sessions_absent,
                            'remaining_sessions' => max(0, $quota - $attended),
                            'has_remaining_sessions' => ($quota - $attended) > 0 || $remainingCredits > 0,
                            // Entered by a request, nothing to renew. `sessions_quota` keeps older apps right.
                            'unlimited_sessions' => $m->hasUnlimitedSessions(),
                            'is_free' => $cohort->isFree(),
                            'live_access' => (bool) ($m->live_access ?? true),
                            'library_access' => $m->hasLibraryNow(),
                            'package_type' => $m->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE,
                            'ends_at' => $m->ends_at?->toDateString(),
                            // Today's prices, for renewing or changing the package.
                            'renewal' => $renewal($cohort),
                            'receipt_pending' => $receiptsUnderReview->contains($cohort->id),
                            'next_session' => $cohortNext ? $formatSessionPayload($cohortNext) : null,
                            'upcoming_sessions' => $cohortSessionsList
                                ->map(fn (ClassroomSession $s) => $formatSessionPayload($s))
                                ->values()
                                ->toArray(),
                        ];
                    })->values()->toArray();

                // Paid subscriptions that ended and can be renewed. Apart from the list above, which older
                // apps read as "inside the cohort".
                $endedMemberships = CohortMember::where('student_id', $user->id)
                    ->whereIn('status', ['active', 'suspended'])
                    ->whereBetween('ends_at', [$now->copy()->subDays(self::ENDED_SHOWN_DAYS), $now])
                    ->with('cohort.teacher:id,name')
                    ->orderByDesc('ends_at')
                    ->get();
                $endedCohorts = $endedMemberships
                    ->filter(fn ($m) => $m->cohort !== null)
                    ->map(function ($m) use ($renewal, $receiptsUnderReview) {
                        $cohort = $m->cohort->asSeenByStudents();

                        return [
                            'cohort_id' => $cohort->id,
                            'cohort_name' => $cohort->name ?? 'فوج دراسي',
                            'subject' => $cohort->subject ?? 'مادة دراسية',
                            'teacher_name' => $cohort->teacher?->name ?? 'الأستاذ',
                            'package_type' => $m->package_type ?? StudyCohort::PACKAGE_FULL_BUNDLE,
                            'ends_at' => $m->ends_at->toDateString(),
                            'receipt_pending' => $receiptsUnderReview->contains($cohort->id),
                            'renewal' => $renewal($cohort),
                        ];
                    })
                    ->filter(fn (array $c) => $c['renewal'] !== null)
                    ->values()->toArray();

                // 4. Protected Recordings across Enrolled Library Cohorts (Real Data)
                $libraryCohortIds = $activeMemberships
                    ->filter(fn ($m) => $m->hasLibraryNow())
                    ->pluck('cohort_id')
                    ->toArray();

                $recentRecordings = !empty($cohortIds)
                    ? SessionRecording::whereIn('cohort_id', $cohortIds)
                        ->where('is_published', true)
                        ->with(['cohort:id,name,subject', 'teacher:id,name', 'session.cohort', 'session.teacher'])
                        ->latest()
                        // The newest of every cohort: a busy cohort must not hide the others.
                        ->groupLimit(20, 'cohort_id')
                        ->get()
                        // Library subscribers never see recordings from before their access began.
                        ->filter(function ($rec) use ($activeMemberships, $libraryCohortIds) {
                            if (! in_array($rec->cohort_id, $libraryCohortIds, true)) {
                                return true;
                            }
                            $member = $activeMemberships->firstWhere('cohort_id', $rec->cohort_id);

                            return $member === null || $member->canWatchRecording($rec);
                        })
                        ->sortByDesc('created_at')
                        ->values()
                        ->map(function ($rec) use ($libraryCohortIds) {
                            $subjectName = $rec->cohort?->subject ?? $rec->session?->cohort?->subject ?? 'مادة دراسية';
                            $teacherName = $rec->teacher?->name ?? $rec->session?->teacher?->name ?? 'الأستاذ';
                            return [
                                'id' => $rec->id,
                                'recording_code' => $rec->recording_code,
                                'cohort_id' => $rec->cohort_id,
                                'cohort_name' => $rec->cohort?->name ?? 'فوجك الدراسي',
                                'title' => $rec->title,
                                'subject' => $subjectName,
                                'teacher_name' => $teacherName,
                                'duration_minutes' => $rec->duration_seconds ? (int) max(1, round($rec->duration_seconds / 60)) : 0,
                                'created_at' => $rec->created_at ? $rec->created_at->locale('ar')->diffForHumans() : 'مؤخراً',
                                'is_accessible' => in_array($rec->cohort_id, $libraryCohortIds, true),
                            ];
                        })->toArray()
                    : [];

                // 5. Attendance summary: the classes really taught in the student's cohorts since they
                // joined. A class the teacher missed is nobody's absence.
                $taught = ! empty($cohortIds)
                    ? ClassroomSession::where('status', ClassroomSession::STATUS_ENDED)
                        ->where('session_category', ClassroomSession::CATEGORY_REGULAR)
                        ->whereNotNull('started_at')
                        ->where('session_id', 'not like', 'LIB_%') // a video put in the library, not a class
                        ->where(fn ($q) => $q->whereNull('quota_outcome')
                            ->orWhereNotIn('quota_outcome', [ClassroomSession::OUTCOME_NOT_HELD, ClassroomSession::OUTCOME_UNKNOWN]))
                        ->where(function ($q) use ($activeMemberships) {
                            foreach ($activeMemberships->where('live_access', true) as $m) {
                                $q->orWhere(fn ($q) => $q->where('cohort_id', $m->cohort_id)->where('started_at', '>=', $m->joined_at ?? $m->created_at));
                            }
                            $q->orWhereRaw('1 = 0');
                        })
                        ->pluck('session_id')
                    : collect();
                $attendanceCount = $taught->isEmpty() ? 0
                    : ClassroomAttendance::where('user_id', $user->id)->whereIn('session_id', $taught)->distinct()->count('session_id');
                $totalSessions = $taught->count();
                $attendanceRate = $totalSessions > 0
                    ? (int) min(100, round(($attendanceCount / $totalSessions) * 100))
                    : 100;

                // 6. Recent Notifications (Real DB Notifications)
                $notifications = AppNotification::forUser($user->id)
                    ->latest()
                    ->take(10)
                    ->get()
                    ->map(function (AppNotification $n) {
                        $api = $n->toApiArray();

                        return $api + ['time' => $api['time_ago']];
                    })
                    ->toArray();

                $hasActiveSub = $activeCohortsCount > 0 || $remainingCredits > 0;
                $hasLibrarySub = ! empty($libraryCohortIds);
                $latestEndDate = $activeMemberships->pluck('ends_at')->filter()->sortDesc()->first();

                return [
                    'student' => [
                        'id' => $user->id,
                        'name' => $user->name,
                        'email' => $user->email,
                        'role' => $user->role ?? 'student',
                        'student_id' => $user->student_id ?: ('STU_' . str_pad((string) $user->id, 4, '0', STR_PAD_LEFT) . '_2026'),
                        'guardian_link_code' => $user->guardian_link_code,
                        // Older apps show this field: it is the same secret code.
                        'family_code' => $user->guardian_link_code,
                        'avatar_url' => StudentPhotoService::url($user),
                        'wilaya' => $user->wilaya,
                        'academic_level' => $user->academic_level,
                        'stream' => $user->stream,
                    ],
                    'next_session' => $nextSessionData,
                    'subscriptions' => [
                        'package_name' => $hasActiveSub
                            ? ($hasLibrarySub ? 'باقة الأفواج النشطة والمكتبة الرقمية' : 'باقة الحصص المباشرة فقط')
                            : 'لا يوجد اشتراك نشط',
                        'remaining_credits' => (int) $remainingCredits,
                        'remaining_sessions' => $remainingCohortSessions,
                        'sessions_attended' => $sessionsAttendedTotal,
                        'sessions_quota' => $sessionsQuotaTotal,
                        'active_cohorts_count' => (int) $activeCohortsCount,
                        'library_access' => $hasLibrarySub,
                        'status' => $hasActiveSub ? 'active' : 'inactive',
                        'expires_at' => $latestEndDate?->toDateString() ?? '',
                    ],
                    'today_schedule' => $todaySchedule,
                    'enrolled_cohorts' => $enrolledCohorts,
                    'ended_cohorts' => $endedCohorts,
                    'recent_recordings' => $recentRecordings,
                    'attendance' => [
                        'attendance_rate' => $attendanceRate,
                        'attended_sessions' => $attendanceCount,
                        'total_sessions' => $totalSessions,
                    ],
                    'notifications' => $notifications,
                ];
        };

        $data = \Illuminate\Support\Facades\Cache::remember(
            $cacheKey,
            \App\Services\CacheManagerService::TTL_STUDENT_DASHBOARD,
            $buildPayload
        );

        // If any cached session expired since it was cached, invalidate and rebuild cleanly.
        $isSessionMapExpired = static function (?array $item): bool {
            if (! $item || empty($item['scheduled_at'])) {
                return false;
            }
            $dur = (int) ($item['duration_minutes'] ?? 120);
            $closesAt = Carbon::parse($item['scheduled_at'])
                ->addMinutes(($dur > 0 ? $dur : 120) + ClassroomSession::GRACE_END_MINUTES);
            return Carbon::now()->gt($closesAt);
        };

        $hasStale = $isSessionMapExpired($data['next_session'] ?? null)
            || collect($data['today_schedule'] ?? [])->contains(fn ($s) => $isSessionMapExpired(is_array($s) ? $s : (array) $s))
            || collect($data['enrolled_cohorts'] ?? [])->contains(fn ($c) => $isSessionMapExpired(
                isset($c['next_session']) && is_array($c['next_session']) ? $c['next_session'] : null
            ));

        if ($hasStale) {
            \Illuminate\Support\Facades\Cache::forget($cacheKey);
            $data = \Illuminate\Support\Facades\Cache::remember(
                $cacheKey,
                \App\Services\CacheManagerService::TTL_STUDENT_DASHBOARD,
                $buildPayload
            );
        }

        return response()->json([
            'status' => 'success',
            'data' => $data,
        ]);
    }
}
