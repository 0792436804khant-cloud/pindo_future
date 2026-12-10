<?php

namespace App\Support\Admin;

/**
 * Academic levels as short codes for staff scopes. Levels are stored as free text by the apps
 * ("3AS BAC (السنة الثالثة ثانوي - بكالوريا)", "ثالثة ثانوي (BAC)"...), so each code carries the
 * fragments that identify it.
 */
final class AcademicLevels
{
    /** code => [Arabic label, fragments matched case-insensitively] */
    public const LEVELS = [
        '3AS' => ['الثالثة ثانوي (بكالوريا)', ['3AS', 'ثالثة ثانوي', 'الثالثة ثانوي', 'BAC']],
        '2AS' => ['الثانية ثانوي', ['2AS', 'ثانية ثانوي', 'الثانية ثانوي']],
        '1AS' => ['الأولى ثانوي', ['1AS', 'أولى ثانوي', 'الأولى ثانوي']],
        '4AM' => ['الرابعة متوسط (BEM)', ['4AM', 'رابعة متوسط', 'الرابعة متوسط', 'BEM']],
        '3AM' => ['الثالثة متوسط', ['3AM', 'ثالثة متوسط', 'الثالثة متوسط']],
        '2AM' => ['الثانية متوسط', ['2AM', 'ثانية متوسط', 'الثانية متوسط']],
        '1AM' => ['الأولى متوسط', ['1AM', 'أولى متوسط', 'الأولى متوسط']],
        '5AP' => ['الخامسة ابتدائي', ['5AP', 'خامسة ابتدائي', 'الخامسة ابتدائي']],
        '4AP' => ['الرابعة ابتدائي', ['4AP', 'رابعة ابتدائي', 'الرابعة ابتدائي']],
        '3AP' => ['الثالثة ابتدائي', ['3AP', 'ثالثة ابتدائي', 'الثالثة ابتدائي']],
        '2AP' => ['الثانية ابتدائي', ['2AP', 'ثانية ابتدائي', 'الثانية ابتدائي']],
        '1AP' => ['الأولى ابتدائي', ['1AP', 'أولى ابتدائي', 'الأولى ابتدائي']],
        'UNIV' => ['الجامعي', ['L1', 'L2', 'L3', 'M1', 'M2', 'ليسانس', 'ماستر', 'جامع', 'Ingéniorat', 'Médecine']],
    ];

    /** @return array<string, string> */
    public static function options(): array
    {
        return array_map(fn (array $level) => $level[0], self::LEVELS);
    }

    /** @return list<string> lower-cased fragments for the given codes */
    public static function fragments(array $codes): array
    {
        $out = [];
        foreach ($codes as $code) {
            foreach (self::LEVELS[$code][1] ?? [$code] as $fragment) {
                $out[] = mb_strtolower($fragment);
            }
        }

        return array_values(array_unique($out));
    }

    /** True when a free-text level (or list of them) belongs to one of the codes. */
    public static function matches(array $codes, string|array|null $value): bool
    {
        $text = mb_strtolower(is_array($value) ? implode(' | ', $value) : (string) $value);
        if ($text === '') {
            return false;
        }
        foreach (self::fragments($codes) as $fragment) {
            if (str_contains($text, $fragment)) {
                return true;
            }
        }

        return false;
    }
}
