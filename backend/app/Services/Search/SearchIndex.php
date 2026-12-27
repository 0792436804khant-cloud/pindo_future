<?php

namespace App\Services\Search;

use App\Models\Institution;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Institutions\InstitutionService;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Everything that can be found, already prepared for comparison and kept in the cache, so that a
 * search per typed letter costs no database query. Changing a name forgets it at once; the rest
 * (numbers of students) follows within a few minutes.
 */
class SearchIndex
{
    public const TEACHER = 'teacher';
    public const INSTITUTION = 'institution';
    public const COHORT = 'cohort';

    private const KEY = 'search:index:v1';

    private const SECONDS = 300;

    public static function forget(): void
    {
        // Not before the change is visible to others, or they would cache the old name again.
        DB::afterCommit(fn () => Cache::forget(self::KEY));
    }

    /** @return list<array<string, mixed>> */
    public function entries(): array
    {
        return Cache::remember(self::KEY, self::SECONDS, fn () => [...$this->teachers(), ...$this->institutions(), ...$this->cohorts()]);
    }

    private function teachers(): array
    {
        $students = StudyCohort::where('is_active', true)->selectRaw('teacher_id, sum(enrolled_count) as n')->groupBy('teacher_id')->pluck('n', 'teacher_id');

        return User::where('role', 'teacher')->whereNull('suspended_at')->with('teacherPlatform:id,user_id,headline,settings')
            ->get(['id', 'name', 'teacher_id', 'is_verified', 'teaching_subjects', 'teaching_levels', 'wilaya'])
            ->map(function (User $t) use ($students) {
                $subjects = array_values(array_filter((array) $t->teaching_subjects, 'is_string'));
                $headline = $t->teacherPlatform?->headline;

                return self::entry(self::TEACHER, $t->id, $t->name, [$t->teacher_id, $headline, ...$subjects, ...array_filter((array) $t->teaching_levels, 'is_string')], (int) ($students[$t->id] ?? 0), [
                    'subtitle' => implode(' • ', array_slice($subjects, 0, 3)) ?: ($headline ?? 'أستاذ'),
                    'image_url' => $t->teacherPlatform?->settings['avatar_url'] ?? null,
                    'verified' => (bool) $t->is_verified,
                    'teacher_id' => $t->teacher_id,
                ]);
            })->all();
    }

    private function institutions(): array
    {
        return Institution::approved()->withSum(['cohorts as students' => fn ($q) => $q->where('is_active', true)], 'enrolled_count')->get()
            ->map(function (Institution $i) {
                $type = InstitutionService::TYPE_LABELS[$i->type] ?? '';
                $specialties = collect((array) $i->specialties)->map(fn ($s) => is_array($s) ? ($s['label'] ?? $s['name'] ?? null) : $s)->filter(fn ($s) => is_string($s))->all();

                return self::entry(self::INSTITUTION, $i->id, $i->name, [$type, $i->headline, $i->city, ...$specialties], (int) $i->students, [
                    'subtitle' => collect([$type, $i->city])->filter()->implode(' • '),
                    'image_url' => $i->logo_path ? Storage::disk('public')->url($i->logo_path) : null,
                    'verified' => true,
                    'slug' => $i->slug,
                    'institution_type' => $i->type,
                ]);
            })->all();
    }

    private function cohorts(): array
    {
        return StudyCohort::openToStudents()
            ->whereHas('teacher', fn ($q) => $q->whereNull('suspended_at'))
            ->where(fn ($q) => $q->whereNull('institution_id')->orWhereHas('institution', fn ($i) => $i->approved()))
            ->with(['teacher:id,name,teacher_id', 'institution:id,name,slug,type'])->get()
            ->map(fn (StudyCohort $c) => $c->asSeenByStudents())
            ->map(fn (StudyCohort $c) => self::entry(self::COHORT, $c->id, $c->name,
                [$c->subject, $c->stream, $c->academic_level, $c->teacher?->name, $c->institution?->name, Str::limit((string) $c->description, 300, '')], (int) $c->enrolled_count, [
                    'subtitle' => collect([$c->subject, $c->institution?->name ?? $c->teacher?->name])->filter()->implode(' • '),
                    'image_url' => null,
                    'verified' => false,
                    'teacher_id' => $c->teacher?->teacher_id,
                    'slug' => $c->institution?->slug,
                    'institution_type' => $c->institution?->type,
                    'offers' => collect(StudyCohort::PACKAGES)->filter(fn ($p) => $c->sellsPackage($p))->map(fn ($p) => Order::PRODUCT_LABELS[$p])->values()->all(),
                ]))->all();
    }

    /**
     * @param  list<?string>  $keywords  what else finds it: subjects, number, city...
     * @param  array<string, mixed>  $shown  what the app displays
     */
    public static function entry(string $type, int $id, string $name, array $keywords, int $weight, array $shown): array
    {
        $normalized = SearchText::normalize($name);
        $words = SearchText::words($normalized);
        $sounds = [];
        foreach (array_keys($words) as $i) {
            // Joined from each word on: "benali" is "بن علي", "abdelkader" is "عبد القادر".
            $sounds[] = SearchText::sound($words[$i]);
            $sounds[] = SearchText::sound(implode('', array_slice($words, $i)));
        }
        $keywordText = SearchText::normalize(implode(' ', array_filter($keywords)));

        return [
            'type' => $type, 'id' => $id, 'name' => $name,
            '_name' => $normalized,
            '_words' => SearchText::withoutArticle($words),
            '_sounds' => array_values(array_unique(array_filter($sounds))),
            '_arabic' => SearchText::isArabic($normalized),
            '_keywords' => SearchText::withoutArticle(array_unique(SearchText::words($keywordText))),
            '_text' => $keywordText,
            '_weight' => $weight,
        ] + $shown;
    }
}
