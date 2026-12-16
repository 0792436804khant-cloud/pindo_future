<?php

namespace App\Support;

/**
 * The three teaching tracks and what describes a cohort or course in each.
 *
 * - school: school support (primary to university), described by subject and academic level.
 * - languages: a language and a CEFR level.
 * - academy: a non-language skill (programming, design, Quran...) with a free level.
 */
final class TeachingTracks
{
    public const SCHOOL = 'school';
    public const LANGUAGES = 'languages';
    public const ACADEMY = 'academy';

    public const ALL = [self::SCHOOL, self::LANGUAGES, self::ACADEMY];

    public const LABELS = [
        self::SCHOOL => 'الدعم المدرسي',
        self::LANGUAGES => 'اللغات',
        self::ACADEMY => 'الأكاديمية',
    ];

    /** Common European Framework levels, in order. */
    public const CEFR_LEVELS = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];

    public const CEFR_LABELS = [
        'A1' => 'A1 مبتدئ',
        'A2' => 'A2 أساسي',
        'B1' => 'B1 متوسط',
        'B2' => 'B2 فوق المتوسط',
        'C1' => 'C1 متقدم',
        'C2' => 'C2 متمكن',
    ];

    /** Languages taught (ISO 639-1). Arabic is for non-native speakers. */
    public const LANGUAGES_TAUGHT = [
        'en' => 'الإنجليزية',
        'fr' => 'الفرنسية',
        'de' => 'الألمانية',
        'es' => 'الإسبانية',
        'it' => 'الإيطالية',
        'tr' => 'التركية',
        'zh' => 'الصينية',
        'ja' => 'اليابانية',
        'ko' => 'الكورية',
        'ru' => 'الروسية',
        'ar' => 'العربية لغير الناطقين بها',
    ];

    /** Academy fields: skills other than languages. */
    public const ACADEMY_FIELDS = [
        'programming' => 'البرمجة',
        'design' => 'التصميم',
        'quran' => 'القرآن والتجويد',
        'music' => 'الموسيقى',
        'marketing' => 'التسويق الرقمي',
        'photography' => 'التصوير والمونتاج',
        'business' => 'إدارة الأعمال',
        'other' => 'مجالات أخرى',
    ];

    public static function isValid(?string $track): bool
    {
        return in_array($track, self::ALL, true);
    }

    /** Validation rules for the track fields of a cohort or course form. */
    public static function rules(): array
    {
        return [
            'track' => ['sometimes', 'string', 'in:' . implode(',', self::ALL)],
            'language' => ['nullable', 'required_if:track,' . self::LANGUAGES, 'string', 'in:' . implode(',', array_keys(self::LANGUAGES_TAUGHT))],
            'cefr_level' => ['nullable', 'required_if:track,' . self::LANGUAGES, 'string', 'in:' . implode(',', self::CEFR_LEVELS)],
            'field' => ['nullable', 'required_if:track,' . self::ACADEMY, 'string', 'in:' . implode(',', array_keys(self::ACADEMY_FIELDS))],
            'level_label' => ['nullable', 'string', 'max:60'],
        ];
    }

    /** The whole catalog, for the apps' forms and filters. */
    public static function catalog(): array
    {
        $pairs = fn (array $map) => array_map(fn ($k, $v) => ['value' => $k, 'label' => $v], array_keys($map), $map);

        return [
            'tracks' => $pairs(self::LABELS),
            'languages' => $pairs(self::LANGUAGES_TAUGHT),
            'cefr_levels' => $pairs(self::CEFR_LABELS),
            'academy_fields' => $pairs(self::ACADEMY_FIELDS),
        ];
    }
}
