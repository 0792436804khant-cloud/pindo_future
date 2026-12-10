<?php

namespace App\Services\Admin;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Models\TeacherEarning;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;

/** Aggregated figures for the analytics page and the CSV exports. No per-student data. */
class ReportsService
{
    /** @return list<array{month: string, gross: float, platform_fee: float, teacher_net: float, orders: int}> */
    public function monthlyRevenue(int $months = 12): array
    {
        $from = now()->startOfMonth()->subMonths($months - 1);
        $rows = TeacherEarning::where('created_at', '>=', $from)->get(['created_at', 'gross_amount', 'platform_fee', 'net_amount'])
            ->groupBy(fn ($e) => $e->created_at->format('Y-m'));

        return $this->months($from, $months)->map(fn (string $m) => [
            'month' => $m,
            'gross' => round((float) ($rows[$m] ?? collect())->sum('gross_amount'), 2),
            'platform_fee' => round((float) ($rows[$m] ?? collect())->sum('platform_fee'), 2),
            'teacher_net' => round((float) ($rows[$m] ?? collect())->sum('net_amount'), 2),
            'orders' => ($rows[$m] ?? collect())->count(),
        ])->all();
    }

    /** @return list<array{month: string, students: int, teachers: int, parents: int}> */
    public function monthlyRegistrations(int $months = 12): array
    {
        $from = now()->startOfMonth()->subMonths($months - 1);
        $rows = User::whereIn('role', ['student', 'teacher', 'parent'])->where('created_at', '>=', $from)
            ->get(['created_at', 'role'])
            ->groupBy(fn ($u) => $u->created_at->format('Y-m'));

        return $this->months($from, $months)->map(function (string $m) use ($rows) {
            $month = $rows[$m] ?? collect();

            return [
                'month' => $m,
                'students' => $month->where('role', 'student')->count(),
                'teachers' => $month->where('role', 'teacher')->count(),
                'parents' => $month->where('role', 'parent')->count(),
            ];
        })->all();
    }

    /** @return list<array{teacher: string, wilaya: ?int, cohorts: int, students: int, sessions_30d: int, net_earnings: float}> */
    public function topTeachers(int $limit = 20): array
    {
        $teachers = User::where('role', 'teacher')->where('is_verified', true)->get(['id', 'name', 'wilaya']);
        $cohorts = StudyCohort::whereIn('teacher_id', $teachers->pluck('id'))->get(['id', 'teacher_id'])->groupBy('teacher_id');
        $earnings = TeacherEarning::whereIn('teacher_id', $teachers->pluck('id'))->selectRaw('teacher_id, SUM(net_amount) as total')->groupBy('teacher_id')->pluck('total', 'teacher_id');
        $sessions = ClassroomSession::where('status', ClassroomSession::STATUS_ENDED)->where('ended_at', '>=', now()->subDays(30))
            ->selectRaw('user_id, COUNT(*) as n')->groupBy('user_id')->pluck('n', 'user_id');

        return $teachers->map(function (User $t) use ($cohorts, $earnings, $sessions) {
            $ids = ($cohorts[$t->id] ?? collect())->pluck('id');

            return [
                'teacher' => $t->name,
                'wilaya' => $t->wilaya,
                'cohorts' => $ids->count(),
                'students' => $ids->isEmpty() ? 0 : CohortMember::whereIn('cohort_id', $ids)->where('status', 'active')->distinct('student_id')->count('student_id'),
                'sessions_30d' => (int) ($sessions[$t->id] ?? 0),
                'net_earnings' => round((float) ($earnings[$t->id] ?? 0), 2),
            ];
        })->sortByDesc('students')->take($limit)->values()->all();
    }

    /** @return list<array{cohort: string, teacher: string, subject: string, enrolled: int, capacity: ?int, fill: ?int}> */
    public function cohortFill(): array
    {
        return StudyCohort::with('teacher:id,name')->where('is_active', true)->get()
            ->map(fn (StudyCohort $c) => [
                'cohort' => $c->name,
                'teacher' => (string) $c->teacher?->name,
                'subject' => (string) $c->subject,
                'enrolled' => (int) $c->enrolled_count,
                'capacity' => $c->max_students ? (int) $c->max_students : null,
                'fill' => $c->max_students ? (int) round($c->enrolled_count * 100 / max(1, $c->max_students)) : null,
            ])->sortByDesc('enrolled')->values()->all();
    }

    /** Students per academic level, small groups (< K) merged into "أخرى". @return array<string, int> */
    public function studentsByLevel(): array
    {
        $counts = User::where('role', 'student')->selectRaw("COALESCE(academic_level, '—') as level, COUNT(*) as n")->groupBy('level')->pluck('n', 'level');
        $out = [];
        $other = 0;
        foreach ($counts as $level => $n) {
            if ($n >= GeoStatsService::K_MIN) {
                $out[(string) $level] = (int) $n;
            } else {
                $other += (int) $n;
            }
        }
        arsort($out);
        if ($other > 0) {
            $out['مستويات أخرى'] = $other;
        }

        return $out;
    }

    private function months(Carbon $from, int $count): Collection
    {
        return collect(range(0, $count - 1))->map(fn ($i) => $from->copy()->addMonths($i)->format('Y-m'));
    }
}
