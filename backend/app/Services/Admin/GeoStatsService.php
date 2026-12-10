<?php

namespace App\Services\Admin;

use App\Models\Commune;
use App\Models\User;
use App\Services\BilingualTaxonomyService;
use Illuminate\Support\Facades\DB;

/**
 * Geographic statistics for the map and reports. Students are only ever counted per wilaya, and a
 * wilaya with fewer than K_MIN students is not shown on its own (k-anonymity): it is merged into
 * "other wilayas". Teachers are placed at the centre of their commune, never at an address.
 */
class GeoStatsService
{
    public const K_MIN = 10;

    public function __construct(private readonly StaffScopeService $scopes) {}

    /** @return array<int, int> wilaya code => verified teachers */
    public function teachersByWilaya(?User $staff = null, bool $verifiedOnly = true): array
    {
        $query = User::query()->where('role', 'teacher')->whereNotNull('wilaya');
        if ($verifiedOnly) {
            $query->where('is_verified', true);
        }
        $this->scopes->users($query, $staff, 'teacher');

        return $query->select('wilaya', DB::raw('COUNT(*) as n'))->groupBy('wilaya')->pluck('n', 'wilaya')
            ->mapWithKeys(fn ($n, $w) => [(int) $w => (int) $n])->all();
    }

    /**
     * @return array{by_wilaya: array<int, int>, hidden: list<int>, other: int, total: int}
     *         by_wilaya only holds wilayas with at least K_MIN students.
     */
    public function studentsByWilaya(?User $staff = null): array
    {
        $query = User::query()->where('role', 'student')->whereNotNull('wilaya');
        $this->scopes->users($query, $staff, 'student');
        $counts = $query->select('wilaya', DB::raw('COUNT(*) as n'))->groupBy('wilaya')->pluck('n', 'wilaya');

        $shown = [];
        $hidden = [];
        $other = 0;
        foreach ($counts as $wilaya => $n) {
            if ((int) $n >= self::K_MIN) {
                $shown[(int) $wilaya] = (int) $n;
            } else {
                $hidden[] = (int) $wilaya;
                $other += (int) $n;
            }
        }
        arsort($shown);

        return ['by_wilaya' => $shown, 'hidden' => $hidden, 'other' => $other, 'total' => array_sum($shown) + $other];
    }

    /** @return list<array{commune: string, wilaya: string, lat: float, lng: float, teachers: int, subjects: list<string>}> */
    public function teacherCommunes(?User $staff = null): array
    {
        $query = User::query()->where('role', 'teacher')->where('is_verified', true)->whereNotNull('commune_id');
        $this->scopes->users($query, $staff, 'teacher');
        $teachers = $query->get(['id', 'commune_id', 'teaching_subjects']);
        $communes = Commune::whereIn('id', $teachers->pluck('commune_id')->unique())->get()->keyBy('id');

        return $teachers->groupBy('commune_id')->map(function ($group, $communeId) use ($communes) {
            $commune = $communes[$communeId] ?? null;
            if (! $commune || $commune->latitude === null) {
                return null;
            }
            $subjects = $group->flatMap(fn ($t) => (array) ($t->teaching_subjects ?? []))->countBy()->sortDesc()->keys()->take(4)->values()->all();

            return [
                'commune' => $commune->name_ar,
                'wilaya' => BilingualTaxonomyService::WILAYAS[$commune->wilaya_code][1] ?? (string) $commune->wilaya_code,
                'lat' => (float) $commune->latitude,
                'lng' => (float) $commune->longitude,
                'teachers' => $group->count(),
                'subjects' => $subjects,
            ];
        })->filter()->values()->all();
    }

    public function verifiedTeachersWithoutCommune(?User $staff = null): int
    {
        $query = User::query()->where('role', 'teacher')->where('is_verified', true)->whereNull('commune_id');

        return $this->scopes->users($query, $staff, 'teacher')->count();
    }
}
