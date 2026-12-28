<?php

namespace App\Services\Teachers;

use App\Models\AppNotification;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\TeacherFollower;
use App\Models\User;
use App\Services\NotificationService;
use Illuminate\Support\Facades\DB;

/** Following a teacher's page: the student finds it again and hears about each new cohort. */
class TeacherFollowService
{
    public function __construct(private readonly NotificationService $notifications) {}

    /** The teacher behind a public code (TCH_…); a frozen account has no page to follow. */
    public function teacher(string $teacherId): User
    {
        return User::where('role', Role::TEACHER)->where('teacher_id', $teacherId)->whereNull('suspended_at')->firstOrFail();
    }

    public function follow(User $student, User $teacher): void
    {
        // Pressing twice, or on two phones at once, stays one row.
        TeacherFollower::insertOrIgnore([
            'teacher_id' => $teacher->id,
            'student_id' => $student->id,
            'created_at' => now(),
            'updated_at' => now(),
        ]);
    }

    public function unfollow(User $student, User $teacher): void
    {
        TeacherFollower::where('teacher_id', $teacher->id)->where('student_id', $student->id)->delete();
    }

    /** @return array{is_following: bool, followers: int} */
    public function state(User $teacher, ?User $viewer): array
    {
        return [
            'is_following' => $viewer !== null
                && TeacherFollower::where('teacher_id', $teacher->id)->where('student_id', $viewer->id)->exists(),
            'followers' => TeacherFollower::where('teacher_id', $teacher->id)->count(),
        ];
    }

    /** @return list<array<string, mixed>> teachers this student follows, last followed first */
    public function followedBy(User $student): array
    {
        $teachers = User::join('teacher_followers', 'teacher_followers.teacher_id', '=', 'users.id')
            ->where('teacher_followers.student_id', $student->id)
            ->whereNull('users.suspended_at')
            ->orderByDesc('teacher_followers.id')
            ->with('teacherPlatform')
            ->get(['users.id', 'users.name', 'users.teacher_id', 'users.is_verified', 'users.teaching_subjects']);
        $open = StudyCohort::listed()->whereIn('teacher_id', $teachers->pluck('id'))
            ->selectRaw('teacher_id, count(*) as total')->groupBy('teacher_id')->pluck('total', 'teacher_id');

        return $teachers->map(fn (User $teacher) => [
            'id' => $teacher->id,
            'teacher_id' => $teacher->teacher_id,
            'name' => $teacher->name,
            'is_verified' => (bool) $teacher->is_verified,
            'teaching_subjects' => $teacher->teaching_subjects ?? [],
            'avatar_url' => $teacher->teacherPlatform?->settings['avatar_url'] ?? null,
            'open_cohorts' => (int) ($open[$teacher->id] ?? 0),
        ])->all();
    }

    /**
     * Called when a cohort is saved or approved: tells the followers the first time students can
     * enter it, and never again. @return int followers told
     */
    public function announce(StudyCohort $cohort): int
    {
        // One statement decides, so two saves at the same moment tell nobody twice.
        $isNews = StudyCohort::listed()->whereKey($cohort->id)->whereNull('followers_told_at')
            ->toBase()->update(['followers_told_at' => now()]) === 1;
        $teacher = $isNews ? User::find($cohort->teacher_id) : null;
        if ($teacher === null) {
            return 0;
        }

        $students = TeacherFollower::where('teacher_id', $teacher->id)
            ->whereHas('student', fn ($q) => $q->whereNull('suspended_at'))
            ->pluck('student_id');
        $data = json_encode(['teacher_id' => $teacher->teacher_id, 'cohort_id' => $cohort->id], JSON_UNESCAPED_UNICODE);
        $now = now();
        $this->notifications->insertMany($students->map(fn (int $id) => [
            'user_id' => $id,
            'type' => AppNotification::TYPE_TEACHER_NEW_COHORT,
            'title' => "فوج جديد: {$teacher->name}",
            'body' => "فُتح الفوج «{$cohort->name}» ({$cohort->subject}). افتح صفحة الأستاذ لترى العروض وتنضم.",
            'data' => $data,
            'created_at' => $now,
            'updated_at' => $now,
        ])->all());

        return $students->count();
    }

    /** {@see announce()} once everything around the cohort is really saved. */
    public static function announceWhenSaved(StudyCohort $cohort): void
    {
        if ($cohort->followers_told_at === null && $cohort->is_active) {
            DB::afterCommit(fn () => app(self::class)->announce($cohort));
        }
    }
}
