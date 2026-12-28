<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\CohortMember;
use App\Models\Course;
use App\Models\Enrollment;
use App\Models\StudyCohort;
use App\Models\User;
use App\Support\TeachingTracks;
use App\Services\BilingualTaxonomyService;
use App\Services\Search\SearchIndex;
use App\Services\Search\SearchService;
use App\Services\Teachers\TeacherFollowService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class TeacherPublicController extends Controller
{
    /**
     * List and filter teachers by academic level, year, and subject.
     */
    public function index(Request $request, SearchService $search): JsonResponse
    {
        $level = $request->query('level');
        $year = $request->query('year');
        $subject = $request->query('subject');
        $q = trim((string) $request->query('q', ''));
        // Teachers found by the search box, best match first.
        $found = $q !== '' ? array_flip($search->ids(SearchIndex::TEACHER, mb_substr($q, 0, 100))) : null;
        $limit = (int) $request->query('limit', 0);

        $query = User::where('role', 'teacher')
            ->whereNull('suspended_at')
            ->when($found !== null, fn ($query) => $query->whereIn('id', array_keys($found)))
            ->with(['teacherPlatform', 'classroomSessions' => function ($q) {
                $q->whereIn('status', ['active', 'scheduled'])
                  ->orderByRaw("CASE WHEN status = 'active' THEN 1 ELSE 2 END")
                  ->orderBy('scheduled_at', 'asc');
            }]);

        // Languages & Academies: teachers with an open cohort in that track (and language).
        $track = $request->query('track');
        if (in_array($track, [TeachingTracks::LANGUAGES, TeachingTracks::ACADEMY], true)) {
            $language = $request->query('language');
            $query->whereHas('cohorts', function ($q) use ($track, $language) {
                $q->openToStudents()->where('track', $track);
                if (is_string($language) && $language !== '') {
                    $q->where('language', $language);
                }
            });
        }

        $teachers = $query->get()->when($found !== null, fn ($all) => $all->sortBy(fn (User $teacher) => $found[$teacher->id]))->filter(function (User $teacher) use ($level, $year, $subject) {
            $levels = (array) ($teacher->teaching_levels ?? []);
            $years = (array) ($teacher->teaching_years ?? []);
            $subjects = (array) ($teacher->teaching_subjects ?? []);

            if ($level && !empty($levels)) {
                $hasLevel = false;
                foreach ($levels as $l) {
                    if (stripos($l, $level) !== false || stripos($level, $l) !== false) {
                        $hasLevel = true;
                        break;
                    }
                }
                if (!$hasLevel) return false;
            }

            if ($year && !empty($years)) {
                $hasYear = false;
                foreach ($years as $y) {
                    if (stripos($y, $year) !== false || stripos($year, $y) !== false) {
                        $hasYear = true;
                        break;
                    }
                }
                if (!$hasYear) return false;
            }

            if ($subject && !empty($subjects)) {
                $variants = BilingualTaxonomyService::expandSearchVariants((string) $subject);
                $hasSubject = false;
                foreach ($subjects as $s) {
                    $sLower = mb_strtolower($s);
                    foreach ($variants as $variant) {
                        $vLower = mb_strtolower($variant);
                        if (str_contains($sLower, $vLower) || str_contains($vLower, $sLower)) {
                            $hasSubject = true;
                            break 2;
                        }
                    }
                }
                if (!$hasSubject) return false;
            }

            return true;
        })->values();

        if ($limit > 0) {
            $teachers = $teachers->take(min($limit, SearchService::MAX_LIMIT))->values();
        }

        $now = now();
        $data = $teachers->map(function (User $teacher) use ($now) {
            $platform = $teacher->teacherPlatform;
            $settings = $platform?->settings ?? [];
            $validSessions = $teacher->classroomSessions
                ->filter(fn ($s) => $s->isStillUpcomingOrLive($now));
            $activeSession = $validSessions->first(fn ($s) => $s->isEffectivelyLive($now));
            $totalStudents = Enrollment::whereIn('course_id', Course::where('teacher_id', $teacher->id)->pluck('id'))
                ->distinct('user_id')
                ->count('user_id');

            return [
                'id' => $teacher->id,
                'name' => $teacher->name,
                'teacher_id' => $teacher->teacher_id,
                'deep_link_url' => $teacher->deep_link_url,
                'teaching_levels' => $teacher->teaching_levels ?? [],
                'teaching_years' => $teacher->teaching_years ?? [],
                'teaching_subjects' => $teacher->teaching_subjects ?? [],
                'avatar_url' => $settings['avatar_url'] ?? null,
                'years_of_experience' => $settings['years_of_experience'] ?? null,
                'student_achievements' => $settings['student_achievements'] ?? [],
                'headline' => $platform?->headline ?? 'أستاذ في منصة Pindo Future',
                'bio' => $platform?->bio ?? '',
                'active_session' => $activeSession ? [
                    'id' => $activeSession->id,
                    'session_id' => $activeSession->session_id,
                    'title' => $activeSession->title,
                    'is_live' => true,
                ] : null,
                'metrics' => [
                    'total_courses' => Course::where('teacher_id', $teacher->id)->published()->count(),
                    'total_enrolled_students' => $totalStudents,
                ],
            ];
        });

        return response()->json([
            'status' => 'success',
            'data' => $data,
        ]);
    }

    /**
     * Retrieve public teacher showcase and landing details by teacher_id.
     * Serves deep links: pindofuture.com/teacher/{teacher_id}
     */
    public function show(string $teacherId, TeacherFollowService $follows): JsonResponse
    {
        $teacher = User::where('teacher_id', $teacherId)
            ->with(['teacherPlatform'])
            ->first();

        if (!$teacher) {
            return response()->json([
                'status' => 'error',
                'message' => "Teacher showcase not found for ID: {$teacherId}",
            ], 404);
        }

        // 1. Published Courses with Curriculum Structure
        $courses = Course::where('teacher_id', $teacher->id)
            ->published()
            ->with(['modules.lessons'])
            ->withCount(['students', 'modules', 'lessons'])
            ->orderBy('created_at', 'desc')
            ->get()
            ->map(function (Course $course) {
                return [
                    'id' => $course->id,
                    'title' => $course->title,
                    'slug' => $course->slug,
                    'description' => $course->description,
                    'category' => $course->category,
                    'price' => (float) $course->price,
                    'is_free' => (float) $course->price === 0.0,
                    'thumbnail_url' => $course->thumbnail_url,
                    'modules_count' => $course->modules_count,
                    'lessons_count' => $course->lessons_count,
                    'enrolled_students_count' => $course->students_count,
                    'created_at' => $course->created_at->toIso8601String(),
                ];
            });

        // 2. Upcoming & Active Dynamic Sessions (SES_..., excluding expired windows)
        $now = now();
        $sessions = $teacher->classroomSessions()
            ->whereIn('status', ['active', 'scheduled'])
            ->orderByRaw("CASE WHEN status = 'active' THEN 1 ELSE 2 END")
            ->orderBy('scheduled_at', 'asc')
            ->get()
            ->filter(fn ($session) => $session->isStillUpcomingOrLive($now))
            ->map(function ($session) use ($now) {
                $isLive = $session->isEffectivelyLive($now);
                return [
                    'id' => $session->id,
                    'session_id' => $session->session_id,
                    'title' => $session->title,
                    'description' => $session->description,
                    'status' => $isLive ? 'active' : 'scheduled',
                    'is_live' => $isLive,
                    'max_participants' => $session->max_participants,
                    'scheduled_at' => $session->scheduled_at?->toIso8601String(),
                    'started_at' => $session->started_at?->toIso8601String(),
                ];
            });

        $activeSession = $sessions->firstWhere('is_live', true);

        // 3. Platform Profile & Branding
        $platform = $teacher->teacherPlatform;
        $settings = $platform?->settings ?? [];

        // 4. Aggregate Metrics. Students are those of the cohorts and of the courses, each once.
        $totalStudents = CohortMember::where('status', 'active')
            ->whereIn('cohort_id', StudyCohort::where('teacher_id', $teacher->id)->select('id'))
            ->select('student_id')
            ->union(Enrollment::whereIn('course_id', Course::where('teacher_id', $teacher->id)->select('id'))->select('user_id'))
            ->get()->count();
        // The page is public; a signed-in student also sees whether they follow it.
        $follow = $follows->state($teacher, auth('sanctum')->user());

        return response()->json([
            'status' => 'success',
            'data' => [
                'teacher' => [
                    'id' => $teacher->id,
                    'name' => $teacher->name,
                    'teacher_id' => $teacher->teacher_id,
                    'deep_link_url' => $teacher->deep_link_url,
                    'teaching_levels' => $teacher->teaching_levels ?? [],
                    'teaching_years' => $teacher->teaching_years ?? [],
                    'teaching_subjects' => $teacher->teaching_subjects ?? [],
                    'avatar_url' => $settings['avatar_url'] ?? null,
                    'years_of_experience' => $settings['years_of_experience'] ?? null,
                    'student_achievements' => $settings['student_achievements'] ?? [],
                    'is_verified' => (bool) $teacher->is_verified,
                ],
                'is_following' => $follow['is_following'],
                'platform' => [
                    'headline' => $platform?->headline ?? 'أستاذ في منصة Pindo Future',
                    'bio' => $platform?->bio ?? '',
                    'website_url' => $platform?->website_url,
                    'settings' => \App\Models\TeacherPlatform::publicSettings($settings),
                    'avatar_url' => $settings['avatar_url'] ?? null,
                    'years_of_experience' => $settings['years_of_experience'] ?? null,
                    'student_achievements' => $settings['student_achievements'] ?? [],
                    'cover_image_url' => $settings['cover_image_url'] ?? null,
                ] + app(\App\Services\Profiles\ProfileShowcaseService::class)
                    ->showcase(\App\Services\Profiles\ProfileOwner::teacher($teacher)),
                'metrics' => [
                    'total_courses' => $courses->count(),
                    'total_sessions_hosted' => $teacher->classroomSessions()->count(),
                    'total_enrolled_students' => $totalStudents,
                    'followers' => $follow['followers'],
                    'open_cohorts' => StudyCohort::listed()->where('teacher_id', $teacher->id)->count(),
                ],
                'active_session' => $activeSession,
                'upcoming_sessions' => $sessions->values(),
                'courses' => $courses->values(),
            ],
        ]);
    }
}
