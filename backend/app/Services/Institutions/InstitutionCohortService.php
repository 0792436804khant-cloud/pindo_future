<?php

namespace App\Services\Institutions;

use App\Models\AppNotification;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\CacheManagerService;
use App\Services\Cohorts\CohortCreationService;
use App\Support\InstitutionAccess;
use App\Support\TeachingTracks;

/**
 * The institution's cohorts: created by the owner or a manager, taught by one of its active
 * teachers, in the institution's track. Their money goes to the institution.
 */
class InstitutionCohortService
{
    public function __construct(private readonly CohortCreationService $creator) {}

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

        $cohort->fill($validated)->save();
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
            ->with('teacher:id,name,teacher_id')
            ->orderByDesc('is_active')
            ->orderByDesc('id')
            ->get()
            ->map(fn (StudyCohort $c) => $this->present($c))
            ->all();
    }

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
            'live_sessions_price' => $cohort->live_sessions_price,
            'library_price' => $cohort->library_price,
            'bundle_price' => $cohort->bundle_price,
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
