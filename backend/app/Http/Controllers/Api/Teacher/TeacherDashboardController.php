<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Controller;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Carbon;

class TeacherDashboardController extends Controller
{
    /**
     * Unified Teacher Dashboard Payload
     * Supplies comprehensive metrics for KPIs, Upcoming/Live session,
     * Today's schedule, Groups summary, Finance overview, and Alerts.
     */
    public function index(Request $request): JsonResponse
    {
        $teacher = $request->user();

        $cacheKey = "teacher:dashboard:{$teacher->id}";
        $buildPayload = function () use ($teacher) {
                $now = Carbon::now();

                // 1. Cohorts and Students Metrics
                $cohorts = StudyCohort::where('teacher_id', $teacher->id)
                    ->with(['institution:id,name', 'freeAgreement'])
                    ->withCount(['joinRequests as waiting_requests' => fn ($q) => $q->where('status', \App\Models\CohortJoinRequest::PENDING)])
                    ->orderByDesc('created_at')
                    ->get();
        $cohortIds = $cohorts->pluck('id')->toArray();

        $enrolledStudentsCount = CohortMember::whereIn('cohort_id', $cohortIds)
            ->where('status', 'active')
            ->distinct('student_id')
            ->count('student_id');

        $activeCohortsCount = $cohorts->where('is_active', true)->count();

        // 2. Classroom Sessions Metrics (auto-heal premature or expired active sessions)
        ClassroomSession::where('user_id', $teacher->id)
            ->where('status', ClassroomSession::STATUS_ACTIVE)
            ->get()
            ->each(fn (ClassroomSession $s) => $s->normalizePrematureActiveState($now));

        $sessionsQuery = ClassroomSession::where('user_id', $teacher->id);
        $scheduledSessionsCount = (clone $sessionsQuery)
            ->where('status', ClassroomSession::STATUS_SCHEDULED)
            ->get()
            ->filter(fn (ClassroomSession $s) => $s->isStillUpcomingOrLive($now))
            ->count();

        $completedSessionsCount = (clone $sessionsQuery)
            ->where('status', ClassroomSession::STATUS_ENDED)
            ->count();

        // 3. Expired Credits Students Count (students with 0 balance)
        $memberStudentIds = CohortMember::whereIn('cohort_id', $cohortIds)
            ->pluck('student_id')
            ->unique();

        $expiredCreditsCount = 0;
        foreach ($memberStudentIds as $sId) {
            if (CreditLedger::getStudentBalance($sId) <= 0) {
                $expiredCreditsCount++;
            }
        }

        // 4. Financial KPIs (DZD)
        $earningsQuery = TeacherEarning::where('teacher_id', $teacher->id);
        $totalEarnings = (float) (clone $earningsQuery)->sum('net_amount');
        $grossSales = (float) (clone $earningsQuery)->sum('gross_amount');
        $liveGrossSales = (float) (clone $earningsQuery)->sum('live_gross_amount');
        $libraryGrossSales = (float) (clone $earningsQuery)->sum('library_gross_amount');
        $livePlatformFees = (float) (clone $earningsQuery)->sum('live_platform_fee');
        $libraryPlatformFees = (float) (clone $earningsQuery)->sum('library_platform_fee');
        $totalPlatformFees = (float) (clone $earningsQuery)->sum('platform_fee');
        $availableEarnings = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_AVAILABLE)
            ->sum('net_amount');
        $pendingEarnings = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_PENDING)
            ->sum('net_amount');
        $paidOutEarnings = (float) TeacherEarning::where('teacher_id', $teacher->id)
            ->where('status', TeacherEarning::STATUS_PAID_OUT)
            ->sum('net_amount');

        // 5. Educational Library Recordings
        $libraryRecordingsCount = SessionRecording::where('teacher_id', $teacher->id)->count();

        // 6. Next Upcoming or Currently Live Session (active/open first, then earliest chronologically)
        $orderedUpcoming = ClassroomSession::sortUpcomingCollection(
            ClassroomSession::where('user_id', $teacher->id)
                ->whereIn('status', [ClassroomSession::STATUS_ACTIVE, ClassroomSession::STATUS_SCHEDULED])
                ->with('cohort')
                ->orderBy('scheduled_at', 'asc')
                ->get(),
            $now
        );

        $upcomingSession = $orderedUpcoming->first();

        $upcomingSessionData = null;
        if ($upcomingSession) {
            $effectivelyLive = $upcomingSession->isEffectivelyLive($now);
            $settings = is_array($upcomingSession->settings) ? $upcomingSession->settings : [];
            $upcomingSessionData = [
                'id' => $upcomingSession->id,
                'session_id' => $upcomingSession->session_id,
                'title' => $upcomingSession->title,
                'description' => $upcomingSession->description,
                'cohort_id' => $upcomingSession->cohort_id,
                'cohort_name' => $upcomingSession->cohort?->name ?? 'فوج عام',
                'subject' => $upcomingSession->cohort?->subject ?? 'مادة دراسية',
                'scheduled_at' => $upcomingSession->scheduled_at?->toIso8601String(),
                'duration_minutes' => $upcomingSession->getDurationMinutes(),
                'status' => $effectivelyLive ? ClassroomSession::STATUS_ACTIVE : ClassroomSession::STATUS_SCHEDULED,
                'is_live' => $effectivelyLive,
                'max_participants' => $upcomingSession->max_participants,
                'enrolled_students' => $upcomingSession->cohort?->enrolled_count ?? 0,
                'allow_chat' => (bool) ($settings['allow_chat'] ?? true),
                'record_session' => (bool) ($settings['recording_enabled'] ?? false),
                'mute_on_entry' => (bool) ($settings['mute_on_entry'] ?? true),
                'session_number' => $upcomingSession->session_number,
                'session_category' => $upcomingSession->session_category ?? 'regular',
                'extra_price_dzd' => (float) ($upcomingSession->extra_price_dzd ?? 0.0),
            ];
        }

        // 7. Upcoming Schedule (chronologically ordered across active window + next 31 days)
        $scheduleStart = $now->copy()->subHours(12);
        $scheduleEnd = $now->copy()->addDays(31)->endOfDay();

        $todaySessions = $orderedUpcoming
            ->filter(fn (ClassroomSession $s) => ! $s->scheduled_at || $s->scheduled_at->between($scheduleStart, $scheduleEnd))
            ->sortBy('scheduled_at')
            ->values()
            ->map(function ($s) use ($now) {
                $settings = is_array($s->settings) ? $s->settings : [];
                return [
                    'id' => $s->id,
                    'session_id' => $s->session_id,
                    'cohort_id' => $s->cohort_id,
                    'title' => $s->title,
                    'description' => $s->description,
                    'cohort_name' => $s->cohort?->name ?? 'فوج عام',
                    'subject' => $s->cohort?->subject ?? 'مادة تعليمية',
                    'scheduled_at' => $s->scheduled_at?->toIso8601String(),
                    'time_formatted' => $s->scheduled_at?->copy()->timezone('Africa/Algiers')->format('H:i') ?? '00:00',
                    'duration_minutes' => $s->getDurationMinutes(),
                    'status' => $s->isEffectivelyLive($now) ? ClassroomSession::STATUS_ACTIVE : ClassroomSession::STATUS_SCHEDULED,
                    'allow_chat' => (bool) ($settings['allow_chat'] ?? true),
                    'record_session' => (bool) ($settings['recording_enabled'] ?? false),
                    'mute_on_entry' => (bool) ($settings['mute_on_entry'] ?? true),
                    'session_number' => $s->session_number,
                    'session_category' => $s->session_category ?? 'regular',
                    'extra_price_dzd' => (float) ($s->extra_price_dzd ?? 0.0),
                ];
            });

        // 8. Real In-App Alerts & Notifications
        $notifications = \App\Models\AppNotification::forUser($teacher->id)
            ->latest()
            ->limit(10)
            ->get()
            ->map(function (\App\Models\AppNotification $n) {
                $api = $n->toApiArray();

                return ['id' => (string) $n->id, 'time' => $api['time_ago']] + $api;
            })->toArray();

        // 9. Cohorts Summary
        $cohortsList = $cohorts->map(function ($c) {
            return [
                'id' => $c->id,
                'cohort_code' => $c->cohort_code,
                'name' => $c->name,
                // An institution's cohort: its money is paid to the institution, not to the teacher.
                'institution_id' => $c->institution_id,
                'institution_name' => $c->institution?->name,
                'subject' => $c->subject,
                'academic_level' => $c->academic_level,
                'stream' => $c->stream,
                'enrolled_count' => $c->enrolled_count,
                'max_students' => $c->max_students,
                'monthly_price' => (float) $c->monthly_price,
                'sells_live' => $c->sells_live,
                'live_sessions_price' => (float) $c->live_sessions_price,
                'sells_library' => $c->sells_library,
                'library_price' => (float) $c->library_price,
                'sells_bundle' => $c->sells_bundle,
                'bundle_price' => (float) $c->bundle_price,
                'offers' => $c->offers(),
                'free_review' => app(\App\Services\Cohorts\FreeCohortService::class)->state($c),
                'waiting_requests' => (int) $c->waiting_requests,
                'is_active' => $c->is_active,
                'has_library' => (bool) $c->include_library,
                'included_sessions_count' => (int) ($c->included_sessions_count ?? 8),
                'extra_sessions_count' => (int) ($c->extra_sessions_count ?? 0),
                'extra_sessions_is_paid' => (bool) ($c->extra_sessions_is_paid ?? false),
                'extra_session_price_dzd' => (float) ($c->extra_session_price_dzd ?? 0.0),
            ];
        });

        // 10. Money of the institutions' cohorts this teacher teaches. It is paid to each institution
        // (which pays its teachers), so it is shown apart and never counted in the teacher's earnings.
        $institutionCohorts = $cohorts->whereNotNull('institution_id');
        $institutionIncome = TeacherEarning::whereIn('cohort_id', $institutionCohorts->pluck('id'))
            ->whereNotNull('institution_id')
            ->selectRaw('institution_id, sum(gross_amount) as gross, sum(net_amount) as net, count(*) as payments')
            ->groupBy('institution_id')
            ->get()
            ->keyBy('institution_id');
        $institutionIncomeList = $institutionCohorts->groupBy('institution_id')->map(function ($group, $institutionId) use ($institutionIncome) {
            $row = $institutionIncome->get($institutionId);

            return [
                'institution_id' => (int) $institutionId,
                'institution_name' => $group->first()->institution?->name ?? 'مؤسسة',
                'cohorts_count' => $group->count(),
                'gross_amount' => round((float) ($row->gross ?? 0), 2),
                'net_amount' => round((float) ($row->net ?? 0), 2),
                'payments_count' => (int) ($row->payments ?? 0),
            ];
        })->values();

        // 11. Recent Transactions
        $recentTransactions = TeacherEarning::where('teacher_id', $teacher->id)
            ->with(['order.user', 'course'])
            ->orderBy('created_at', 'desc')
            ->limit(5)
            ->get()
            ->map(function ($e) {
                return [
                    'id' => $e->id,
                    'student_name' => $e->order?->user?->name ?? 'طالب',
                    'title' => $e->course?->title ?? 'اشتراك فوج دراسي',
                    'amount' => (float) $e->net_amount,
                    'status' => $e->status,
                    'date' => $e->created_at->format('Y-m-d H:i'),
                ];
            });

                $payoutService = app(\App\Services\TeacherPayoutService::class);
                $payoutAccounts = $payoutService->getTeacherPayoutAccounts($teacher);
                $payoutRequests = \App\Models\TeacherPayout::where('teacher_id', $teacher->id)
                    ->with('teacher:id,name,email,phone')
                    ->orderByDesc('created_at')
                    ->limit(10)
                    ->get()
                    ->map(fn ($p) => $payoutService->formatPayout($p));

                $teacher->loadMissing('teacherPlatform');
                $platformSettings = $teacher->teacherPlatform?->settings ?? [];

                return [
                    'teacher' => [
                        'id' => $teacher->id,
                        'name' => $teacher->name,
                        'email' => $teacher->email,
                        'teacher_id' => $teacher->teacher_id ?? 'TCH_' . $teacher->id,
                        'avatar_url' => $platformSettings['avatar_url'] ?? null,
                        'is_verified' => (bool) $teacher->is_verified,
                        'years_of_experience' => (int) ($platformSettings['years_of_experience'] ?? 0),
                        'headline' => $teacher->teacherPlatform?->headline ?? '',
                        'subjects' => $teacher->teaching_subjects ?? [],
                        'levels' => $teacher->teaching_levels ?? [],
                        'teaching_years' => $teacher->teaching_years ?? [],
                        'payout_accounts' => $payoutAccounts,
                        'bio' => $teacher->teacherPlatform?->bio ?? '',
                        'cover_image_url' => $platformSettings['cover_image_url'] ?? null,
                        'wilaya' => $platformSettings['wilaya_label'] ?? null,
                        'facebook_url' => $platformSettings['facebook_url'] ?? null,
                        'telegram_url' => $platformSettings['telegram_url'] ?? null,
                        'youtube_url' => $platformSettings['youtube_url'] ?? null,
                    ] + app(\App\Services\Profiles\ProfileShowcaseService::class)
                        ->showcase(\App\Services\Profiles\ProfileOwner::teacher($teacher)),
                    'stats' => [
                        'enrolled_students_count' => $enrolledStudentsCount,
                        'active_cohorts_count' => $activeCohortsCount,
                        'scheduled_sessions_count' => $scheduledSessionsCount,
                        'completed_sessions_count' => $completedSessionsCount,
                        'expired_credits_students_count' => $expiredCreditsCount,
                        'total_earnings' => $totalEarnings,
                        'available_balance' => $availableEarnings,
                        'paid_out_earnings' => $paidOutEarnings,
                        'gross_sales' => $grossSales,
                        'live_gross_sales' => $liveGrossSales,
                        'library_gross_sales' => $libraryGrossSales,
                        'live_platform_fees' => $livePlatformFees,
                        'library_platform_fees' => $libraryPlatformFees,
                        'total_platform_fees' => $totalPlatformFees,
                        'pending_earnings' => $pendingEarnings,
                        'held_earnings' => (float) (clone $earningsQuery)->where('status', TeacherEarning::STATUS_HELD)->sum('net_amount'),
                        'library_recordings_count' => $libraryRecordingsCount,
                    ],
                    'upcoming_session' => $upcomingSessionData,
                    'today_schedule' => $todaySessions,
                    'notifications' => $notifications,
                    'cohorts' => $cohortsList,
                    'recent_transactions' => $recentTransactions,
                    'institution_income' => $institutionIncomeList,
                    'payout_requests' => $payoutRequests,
                ];
        };

        $data = \Illuminate\Support\Facades\Cache::remember(
            $cacheKey,
            \App\Services\CacheManagerService::TTL_TEACHER_DASHBOARD,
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

        $hasStale = $isSessionMapExpired($data['upcoming_session'] ?? null)
            || collect($data['today_schedule'] ?? [])->contains(fn ($s) => $isSessionMapExpired(is_array($s) ? $s : (array) $s));

        if ($hasStale) {
            \Illuminate\Support\Facades\Cache::forget($cacheKey);
            $data = \Illuminate\Support\Facades\Cache::remember(
                $cacheKey,
                \App\Services\CacheManagerService::TTL_TEACHER_DASHBOARD,
                $buildPayload
            );
        }

        return response()->json([
            'status' => 'success',
            'data' => $data,
        ]);
    }
}
