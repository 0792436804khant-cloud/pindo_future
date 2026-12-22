<?php

namespace App\Services;

use App\Models\User;

/**
 * Free-text teacher search used by the student's search box.
 *
 * Every word typed must appear somewhere in the teacher's name, teacher ID, email, headline,
 * subjects or levels, in any order ("zennir mehdi" finds "Mehdi Zennir"). Matching ignores case,
 * Arabic diacritics and the usual spelling variants (أ/إ/آ, ة/ه, ى/ي). A subject word also matches
 * its Arabic/French synonyms ("math" finds "الرياضيات").
 */
class TeacherSearchService
{
    public const MAX_WORDS = 6;

    public const MAX_LIMIT = 50;

    /** Words shorter than this are not expanded into subject synonyms (too broad). */
    private const MIN_SYNONYM_LENGTH = 4;

    /** @return list<string> normalized search words, empty when nothing usable was typed */
    public static function words(string $query): array
    {
        $words = preg_split('/\s+/u', self::normalize($query), -1, PREG_SPLIT_NO_EMPTY) ?: [];

        return array_slice(array_values(array_unique($words)), 0, self::MAX_WORDS);
    }

    /** @param list<string> $words */
    public static function matches(User $teacher, array $words): bool
    {
        $haystack = self::haystack($teacher);

        foreach ($words as $word) {
            if (! self::wordMatches($word, $haystack)) {
                return false;
            }
        }

        return true;
    }

    public static function normalize(string $text): string
    {
        $text = mb_strtolower(trim($text));
        // Arabic diacritics and tatweel.
        $text = preg_replace('/[\x{064B}-\x{065F}\x{0670}\x{0640}]/u', '', $text) ?? $text;
        $text = strtr($text, ['أ' => 'ا', 'إ' => 'ا', 'آ' => 'ا', 'ٱ' => 'ا', 'ة' => 'ه', 'ى' => 'ي', 'ؤ' => 'و', 'ئ' => 'ي']);
        // Punctuation becomes a space so "zennir," or "t-1001" still match.
        $text = preg_replace('/[^\p{L}\p{N}@.]+/u', ' ', $text) ?? $text;

        return trim(preg_replace('/\s+/u', ' ', $text) ?? $text);
    }

    private static function haystack(User $teacher): string
    {
        $parts = [
            $teacher->name,
            $teacher->teacher_id,
            $teacher->email,
            $teacher->teacherPlatform?->headline,
            implode(' ', (array) ($teacher->teaching_subjects ?? [])),
            implode(' ', (array) ($teacher->teaching_levels ?? [])),
        ];

        return ' ' . self::normalize(implode(' ', array_map('strval', array_filter($parts)))) . ' ';
    }

    private static function wordMatches(string $word, string $haystack): bool
    {
        if (str_contains($haystack, $word)) {
            return true;
        }

        if (mb_strlen($word) < self::MIN_SYNONYM_LENGTH) {
            return false;
        }

        foreach (BilingualTaxonomyService::expandSearchVariants($word) as $variant) {
            $variant = self::normalize((string) $variant);
            // Wilaya codes ("25") would match unrelated teacher IDs.
            if ($variant !== '' && ! ctype_digit($variant) && str_contains($haystack, $variant)) {
                return true;
            }
        }

        return false;
    }
}
