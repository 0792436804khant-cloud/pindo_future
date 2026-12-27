<?php

namespace App\Services\Search;

/** Turns names into comparable text: spelling variants, and names written in the other alphabet. */
class SearchText
{
    /** One sound, one letter, in both alphabets. Vowels are left out: they are written in many ways. */
    private const LATIN_SOUNDS = ['kh' => 'x', 'gh' => 'G', 'ch' => 'S', 'sh' => 'S', 'dj' => 'j', 'dh' => 'd', 'th' => 't', 'ph' => 'f', 'ce' => 's', 'ci' => 's', 'cy' => 's', 'ou' => 'w',
        'c' => 'k', 'q' => 'k', 'g' => 'G', 'v' => 'f', 'p' => 'b', 'x' => 'ks'];

    private const ARABIC_SOUNDS = ['ا' => 'a', 'ع' => 'a', 'ء' => '', 'ب' => 'b', 'ت' => 't', 'ث' => 't', 'ج' => 'j', 'ح' => 'h', 'خ' => 'x', 'د' => 'd', 'ذ' => 'd', 'ر' => 'r', 'ز' => 'z',
        'س' => 's', 'ش' => 'S', 'ص' => 's', 'ض' => 'd', 'ط' => 't', 'ظ' => 'd', 'غ' => 'G', 'ڨ' => 'G', 'گ' => 'G', 'ف' => 'f', 'ڤ' => 'f', 'ق' => 'k', 'ك' => 'k', 'ل' => 'l', 'م' => 'm',
        'ن' => 'n', 'ه' => 'h', 'و' => 'w', 'ي' => 'y', 'پ' => 'b'];

    public static function normalize(string $text): string
    {
        $text = mb_strtolower(trim($text));
        // Accents, Arabic diacritics and hamzas come off: Chérif = cherif, أسامة = اسامه.
        $decomposed = \Normalizer::normalize($text, \Normalizer::FORM_D);
        $text = preg_replace('/\p{Mn}+/u', '', $decomposed === false ? $text : $decomposed) ?? $text;
        $text = strtr($text, ['ٱ' => 'ا', 'ة' => 'ه', 'ى' => 'ي', 'ـ' => '']);
        // Punctuation becomes a space so "zennir," or "t-1001" still match.
        $text = preg_replace('/[^\p{L}\p{N}]+/u', ' ', $text) ?? $text;

        return trim($text);
    }

    /** @return list<string> */
    public static function words(string $normalized): array
    {
        return preg_split('/\s+/u', $normalized, -1, PREG_SPLIT_NO_EMPTY) ?: [];
    }

    /** Also without the article, so that "قاسمي" finds "القاسمي" from its first letter. @return list<string> */
    public static function withoutArticle(array $words): array
    {
        $bare = [];
        foreach ($words as $word) {
            if (mb_strlen($word) > 4 && str_starts_with($word, 'ال')) {
                $bare[] = mb_substr($word, 2);
            }
        }

        return array_values(array_unique([...$words, ...$bare]));
    }

    public static function isArabic(string $word): bool
    {
        return preg_match('/\p{Arabic}/u', $word) === 1;
    }

    /** How a word sounds: "mehdi" and "مهدي" both give "mhd", "yacine" and "ياسين" both give "ysn". */
    public static function sound(string $word): string
    {
        $sound = self::isArabic($word)
            ? strtr($word, self::ARABIC_SOUNDS)
            : preg_replace('/^[aeiou]/', 'a', strtr($word, self::LATIN_SOUNDS));
        $sound = preg_replace('/[^a-zGS]/', '', (string) $sound) ?? '';
        if ($sound === '') {
            return '';
        }
        // Only the first letter keeps its vowel; w and y inside a word are usually long vowels.
        $rest = preg_replace('/[aeiouwy]/', '', substr($sound, 1)) ?? '';
        $rest = strlen($rest) > 1 ? preg_replace('/h$/', '', $rest) : $rest;

        return preg_replace('/(.)\1+/', '$1', $sound[0] . $rest) ?? '';
    }

    /** While typing, the last letter may be half of a sound: "yac" can become "yacine", "k" can become "khaled". @return list<string> */
    public static function typedSounds(string $word): array
    {
        $endings = ['c' => ['s', 'sh'], 's' => ['sh'], 'k' => ['kh'], 'd' => ['dj']][substr($word, -1)] ?? [];
        $sounds = [self::sound($word), ...array_map(fn (string $end) => self::sound(substr($word, 0, -1) . $end), $endings)];

        return array_values(array_unique(array_filter($sounds)));
    }
}
