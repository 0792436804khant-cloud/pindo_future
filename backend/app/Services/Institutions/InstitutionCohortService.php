<?php

namespace App\Services\Institutions;

use App\Models\AppNotification;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortJoinRequest;
use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use App\Services\CacheManagerService;
use App\Services\Cohorts\CohortCreationService;
use App\Services\Cohorts\FreeCohortService;
use App\Support\CohortOffers;
use App\Support\InstitutionAccess;
use App\Support\TeachingTracks;

/**
 * The institution's cohorts: created by the owner or a manager, taught by one of its active
 * teachers, in the institution's track. Their money goes to the institution.
 */
class InstitutionCohortService
{
    public function __construct(
        private readonly CohortCreationService $creator,
        private readonly FreeCohortService $free,
    ) {}

    public function create(Institution $institution, array $validated): StudyCohort
    {
        $teacher = $this->activeTeacher($institution, (int) $validated['teacher_id']);
        $cohort = $this->creator->create($teacher, $validated, $institution);

        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'institution_cohort_assigned',
            'title' => "فوج جديد من {$institution->name}",
            'body' => "أسندت إليك «{$institution->name}» الفوج «{$cohort->name}». تجده مع أفواجك في لوحتك.",
            'data' => ['institution_id' => $institution->id, 'cohort_id' => $cohort->id],
        ]);

        return $cohort;
    }

    public function update(Institution $institution, StudyCohort $cohort, array $validated): StudyCohort
    {
        $this->assertOwns($institution, $cohort);
        $previousTeacher = $cohort->teacher_id;

        if (isset($validated['teacher_id']) && (int) $validated['teacher_id'] !== $previousTeacher) {
            $teacher = $this->activeTeacher($institution, (int) $validated['teacher_id']);
            $cohort->teacher_id = $teacher->id;
            AppNotification::create([
                'user_id' => $teacher->id,
                'type' => 'institution_cohort_assigned',
                'title' => "فوج جديد من {$institution->name}",
                'body' => "أسندت إليك «{$institution->name}» الفوج «{$cohort->name}».",
                'data' => ['institution_id' => $institution->id, 'cohort_id' => $cohort->id],
            ]);
        }
        unset($validated['teacher_id']);

        if (array_intersect(array_keys($validated), ['language', 'cefr_level', 'field', 'level_label']) !== []) {
            $validated = array_merge($validated, CohortCreationService::trackColumns(
                $validated + $cohort->only(['language', 'cefr_level', 'field', 'level_label']),
                $institution
            ));
        }
        unset($validated['track']);

        CohortOffers::fill($cohort, $validated)->save();
        app(CacheManagerService::class)->invalidateTeacher($cohort->teacher_id);
        if ($previousTeacher && $previousTeacher !== $cohort->teacher_id) {
            app(CacheManagerService::class)->invalidateTeacher($previousTeacher);
        }

        return $cohort->refresh();
    }

    /** @return array<int, array<string, mixed>> */
    public function list(Institution $institution): array
    {
        return StudyCohort::where('institution_id', $institution->id)
            ->with(['teacher:id,name,teacher_id', 'freeAgreement'])
            ->withCount(['joinRequests as waiting_requests' => fn ($q) => $q->where('status', CohortJoinRequest::PENDING)])
            ->orderByDesc('is_active')
            ->orderByDesc('id')
            ->get()
            ->map(fn (StudyCohort $c) => $this->forOwner($c))
            ->all();
    }

    /** With the state of the free offers and the students waiting to enter. */
    public function forOwner(StudyCohort $cohort): array
    {
        return $this->present($cohort) + [
            'free_review' => $this->free->state($cohort),
            'waiting_requests' => (int) ($cohort->waiting_requests ?? $cohort->joinRequests()->where('status', CohortJoinRequest::PENDING)->count()),
        ];
    }

    /** What anyone may see. */
    public function present(StudyCohort $cohort): array
    {
        return [
            'id' => $cohort->id,
            'cohort_code' => $cohort->cohort_code,
            'name' => $cohort->name,
            'subject' => $cohort->subject,
            'academic_level' => $cohort->academic_level,
            'track' => $cohort->track,
            'language' => $cohort->language,
            'language_label' => TeachingTracks::LANGUAGES_TAUGHT[$cohort->language] ?? null,
            'cefr_level' => $cohort->cefr_level,
            'field' => $cohort->field,
            'field_label' => TeachingTracks::ACADEMY_FIELDS[$cohort->field] ?? null,
            'level_label' => $cohort->level_label,
            'max_students' => $cohort->max_students,
            'enrolled_count' => $cohort->enrolled_count,
            'monthly_price' => $cohort->monthly_price,
            'sells_live' => $cohort->sells_live,
            'live_sessions_price' => $cohort->live_sessions_price,
            'sells_library' => $cohort->sells_library,
            'library_price' => $cohort->library_price,
            'sells_bundle' => $cohort->sells_bundle,
            'bundle_price' => $cohort->bundle_price,
            'offers' => $cohort->offers(),
            'extra_sessions_count' => (int) $cohort->extra_sessions_count,
            'extra_sessions_is_paid' => (bool) $cohort->extra_sessions_is_paid,
            'extra_session_price_dzd' => (float) $cohort->extra_session_price_dzd,
            'included_sessions_count' => $cohort->included_sessions_count,
            'schedule' => $cohort->schedule ?? [],
            'description' => $cohort->description,
            'is_active' => (bool) $cohort->is_active,
            'teacher' => $cohort->teacher ? [
                'id' => $cohort->teacher->id,
                'name' => $cohort->teacher->name,
                'teacher_id' => $cohort->teacher->teacher_id,
            ] : null,
        ];
    }

    /**
     * Everything the institution follows in one of its cohorts: the teacher, the students and their
     * subscriptions, the sessions the teacher planned with attendance and recordings, and the money.
     * Read-only: the teacher keeps scheduling and running the sessions.
     */
    public function detail(Institution $institution, StudyCohort $cohort): array
    {
        $this->assertOwns($institution, $cohort);
        $cohort->loadMissing('teacher:id,name,teacher_id,email,phone');

        $students = CohortMember::where('cohort_id', $cohort->id)
            ->with('student:id,name,email,phone')
            ->orderByDesc('joined_at')
            ->get()
            ->map(fn (CohortMember $m) => [
                'id' => $m->id,
                'student_id' => $m->student_id,
                'name' => $m->student?->name ?? 'تلميذ',
                'email' => $m->student?->email,
                'phone' => $m->student?->phone,
                'status' => $m->status,
                'package_type' => $m->package_type,
                'price_paid_dzd' => (float) $m->price_paid_dzd,
                'live_access' => (bool) $m->live_access,
                'library_access' => (bool) $m->library_access,
                'sessions_attended' => (int) $m->sessions_attended,
                'sessions_quota' => $m->shownQuota($cohort->sessionsPerCycle()),
                'unlimited_sessions' => $m->hasUnlimitedSessions(),
                'joined_at' => $m->joined_at?->toIso8601String(),
                'ends_at' => $m->ends_at?->toIso8601String(),
            ])->all();

        $sessions = ClassroomSession::where('cohort_id', $cohort->id)
            ->withCount('recordings')
            ->orderByDesc('scheduled_at')
            ->limit(100)
            ->get();
        $attendance = ClassroomAttendance::whereIn('session_id', $sessions->pluck('session_id'))
            ->where('role', '!=', 'teacher')
            ->selectRaw('session_id, count(distinct user_id) as students')
            ->groupBy('session_id')
            ->pluck('students', 'session_id');

        $earnings = TeacherEarning::where('cohort_id', $cohort->id)->where('institution_id', $institution->id);

        return $this->forOwner($cohort) + [
            'teacher_contact' => $cohort->teacher ? [
                'email' => $cohort->teacher->email,
                'phone' => $cohort->teacher->phone,
            ] : null,
            'students' => $students,
            'sessions' => $sessions->map(fn (ClassroomSession $s) => [
                'id' => $s->id,
                'title' => $s->title,
                'session_number' => $s->session_number,
                'session_category' => $s->session_category ?? ClassroomSession::CATEGORY_REGULAR,
                'status' => $s->status,
                'scheduled_at' => $s->scheduled_at?->toIso8601String(),
                'started_at' => $s->started_at?->toIso8601String(),
                'ended_at' => $s->ended_at?->toIso8601String(),
                'duration_minutes' => $s->getDurationMinutes(),
                'attended_students' => (int) ($attendance[$s->session_id] ?? 0),
                'recordings_count' => (int) $s->recordings_count,
            ])->all(),
            'money' => [
                'gross_amount' => round((float) (clone $earnings)->sum('gross_amount'), 2),
                'platform_fee' => round((float) (clone $earnings)->sum('platform_fee'), 2),
                'net_amount' => round((float) (clone $earnings)->sum('net_amount'), 2),
                'payments_count' => (clone $earnings)->count(),
            ],
        ];
    }

    public function assertOwns(Institution $institution, StudyCohort $cohort): void
    {
        if ($cohort->institution_id !== $institution->id) {
            throw new InstitutionException('هذا الفوج لا يتبع مؤسستك.', 404);
        }
    }

    private function activeTeacher(Institution $institution, int $userId): User
    {
        $teacher = User::find($userId);
        if (! $teacher || ! InstitutionAccess::isActiveMember($teacher, $institution)) {
            throw new InstitutionException('اختر أستاذاً من أساتذة المؤسسة النشطين.');
        }

        return $teacher;
    }
}
