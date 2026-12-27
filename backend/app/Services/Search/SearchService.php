<?php

namespace App\Services\Search;

use App\Models\ClassroomSession;
use App\Models\User;
use App\Services\BilingualTaxonomyService;
use App\Support\SessionParticipants;
use Illuminate\Support\Collection;

/**
 * Finds teachers, institutions, cohorts and live classes from the first letter typed. Names that
 * begin with the text come first, then names in the other alphabet ("y" also finds "ياسين"), then
 * subjects, then looser matches. Every typed word must match.
 */
class SearchService
{
    public const LIVE = 'live';

    public const TYPES = [SearchIndex::TEACHER, self::LIVE, 'school', 'academy', SearchIndex::COHORT];

    public const MAX_LIMIT = 50;

    private const MAX_WORDS = 6;

    private const NO_MATCH = 99;

    public function __construct(private readonly SearchIndex $index) {}

    /** @return array{items: list<array<string, mixed>>, total: int} */
    public function find(string $query, ?string $type = null, int $limit = 20, int $offset = 0, ?User $viewer = null): array
    {
        $live = $this->liveSessions();
        $liveTeachers = $live->pluck('teacher_id', 'teacher_id');
        $entries = array_filter([...$live->pluck('entry')->all(), ...$this->index->entries()], fn (array $e) => $this->isOfType($e, $type));

        $ranked = $this->rank($query, $entries, fn (array $e) => $e['type'] === self::LIVE || ($e['type'] === SearchIndex::TEACHER && isset($liveTeachers[$e['id']])));
        $items = array_map(function (array $e) use ($live, $liveTeachers, $viewer) {
            $item = array_filter($e, fn (string $key) => $key[0] !== '_', ARRAY_FILTER_USE_KEY);
            $item['is_live'] = $e['type'] === self::LIVE || ($e['type'] === SearchIndex::TEACHER && isset($liveTeachers[$e['id']]));
            if ($e['type'] === self::LIVE) {
                $item['can_join'] = $viewer !== null && SessionParticipants::allows($live[$e['id']]['session'], $viewer);
            }

            return $item;
        }, array_slice($ranked, $offset, min($limit, self::MAX_LIMIT)));

        return ['items' => $items, 'total' => count($ranked)];
    }

    /** @return list<int> ids of one kind, best first */
    public function ids(string $kind, string $query): array
    {
        return array_column($this->rank($query, array_filter($this->index->entries(), fn (array $e) => $e['type'] === $kind)), 'id');
    }

    /** @param iterable<array<string, mixed>> $entries @return list<array<string, mixed>> */
    private function rank(string $query, iterable $entries, ?callable $isLive = null): array
    {
        $text = SearchText::normalize($query);
        $words = array_map(fn (string $word) => [
            'text' => $word,
            'arabic' => SearchText::isArabic($word),
            'sounds' => SearchText::typedSounds($word),
            'long' => mb_strlen($word) >= 3,
            'subjects' => mb_strlen($word) >= 4 ? $this->synonyms($word) : [],
        ], array_slice(array_values(array_unique(SearchText::words($text))), 0, self::MAX_WORDS));
        // Only punctuation was typed: nothing to look for.
        if ($words === [] && trim($query) !== '') {
            return [];
        }

        $found = [];
        foreach ($entries as $entry) {
            $level = $words === [] || str_starts_with($entry['_name'], $text) ? 0 : $this->level($words, $entry);
            if ($level < self::NO_MATCH) {
                $found[] = [[$level, $isLive !== null && $isLive($entry) ? 0 : 1, $entry['type'] === SearchIndex::COHORT ? 1 : 0, -$entry['_weight'], $entry['_name'], $entry['id']], $entry];
            }
        }
        usort($found, fn (array $a, array $b) => $a[0] <=> $b[0]);

        return array_column($found, 1);
    }

    /** The weakest of its words decides: all of them must be found. */
    private function level(array $words, array $entry): int
    {
        $level = 1;
        foreach ($words as $word) {
            $level = max($level, $this->wordLevel($word, $entry));
            if ($level >= self::NO_MATCH) {
                break;
            }
        }

        return $level;
    }

    private function wordLevel(array $word, array $entry): int
    {
        if ($this->startsAny($entry['_words'], $word['text'])) {
            return 1;
        }
        $sound = $this->soundOf($word['sounds'], $entry['_sounds']);
        if ($sound !== null && $word['arabic'] !== $entry['_arabic']) {
            return 2;
        }
        // One letter means "names that begin with it", not every subject.
        if (mb_strlen($word['text']) < 2) {
            return self::NO_MATCH;
        }
        if ($this->startsAny($entry['_keywords'], $word['text'])) {
            return 3;
        }
        if (! $word['long']) {
            return self::NO_MATCH;
        }
        // "mahdi" for "mehdi", or a piece from the middle of a name.
        if (str_contains($entry['_name'], $word['text']) || ($sound !== null && strlen($sound) >= 3)) {
            return 4;
        }
        if (str_contains($entry['_text'], $word['text'])) {
            return 5;
        }
        foreach ($word['subjects'] as $subject) {
            if (str_contains($entry['_text'], $subject)) {
                return 5;
            }
        }

        return self::NO_MATCH;
    }

    /** @param list<string> $typed @param list<string> $known */
    private function soundOf(array $typed, array $known): ?string
    {
        foreach ($typed as $sound) {
            if ($this->startsAny($known, $sound)) {
                return $sound;
            }
        }

        return null;
    }

    /** @param list<string> $values */
    private function startsAny(array $values, string $prefix): bool
    {
        foreach ($values as $value) {
            if (str_starts_with($value, $prefix)) {
                return true;
            }
        }

        return false;
    }

    /** "math" also finds "الرياضيات". @return list<string> */
    private function synonyms(string $word): array
    {
        return collect(BilingualTaxonomyService::expandSearchVariants($word))
            ->map(fn ($variant) => SearchText::normalize((string) $variant))
            // Wilaya codes ("25") would match unrelated teacher numbers.
            ->filter(fn (string $variant) => $variant !== '' && ! ctype_digit($variant))
            ->unique()->values()->all();
    }

    private function isOfType(array $entry, ?string $type): bool
    {
        return match ($type) {
            null => true,
            'school' => $entry['type'] === SearchIndex::INSTITUTION && $entry['institution_type'] !== 'academy',
            'academy' => $entry['type'] === SearchIndex::INSTITUTION && $entry['institution_type'] === 'academy',
            default => $entry['type'] === $type,
        };
    }

    /** Classes broadcasting right now; never cached, there are few of them. */
    private function liveSessions(): Collection
    {
        return ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)
            ->whereHas('teacher', fn ($q) => $q->whereNull('suspended_at'))
            ->with(['teacher:id,name,teacher_id', 'teacher.teacherPlatform:id,user_id,settings', 'cohort:id,name,subject,institution_id,is_active', 'cohort.institution:id,name,slug,status,type'])
            ->limit(500)->get()
            ->filter(fn (ClassroomSession $s) => $s->isEffectivelyLive() && ($s->cohort?->institution === null || $s->cohort->institution->isApproved()))
            ->mapWithKeys(fn (ClassroomSession $s) => [$s->id => [
                'session' => $s,
                'teacher_id' => $s->user_id,
                'entry' => SearchIndex::entry(self::LIVE, $s->id, (string) $s->title, [$s->teacher?->name, $s->cohort?->name, $s->cohort?->subject, $s->cohort?->institution?->name], 0, [
                    'subtitle' => collect([$s->teacher?->name, $s->cohort?->name])->filter()->implode(' • '),
                    'image_url' => $s->teacher?->teacherPlatform?->settings['avatar_url'] ?? null,
                    'verified' => false,
                    'teacher_id' => $s->teacher?->teacher_id,
                    'slug' => $s->cohort?->institution?->slug,
                    'institution_type' => $s->cohort?->institution?->type,
                    'session_id' => $s->session_id,
                ]),
            ]]);
    }
}
