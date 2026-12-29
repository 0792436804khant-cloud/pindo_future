<?php

namespace App\Filament\Concerns;

use App\Services\BilingualTaxonomyService;

/** Display helpers shared by the control center pages. */
final class AdminFormat
{
    public static function wilaya(?int $code): string
    {
        if (! $code) {
            return '—';
        }
        $name = BilingualTaxonomyService::WILAYAS[$code][1] ?? null;

        return $name ? sprintf('%02d - %s', $code, $name) : (string) $code;
    }

    /** @return array<int, string> code => "25 - قسنطينة" */
    public static function wilayaOptions(): array
    {
        $options = [];
        foreach (BilingualTaxonomyService::WILAYAS as $code => [, $ar]) {
            $options[$code] = sprintf('%02d - %s', $code, $ar);
        }

        return $options;
    }

    public static function dzd(float|int|string|null $amount): string
    {
        // A plain space splits the number in Arabic text: 2 000 was drawn as 000 2.
        return number_format((float) $amount, 0, '.', "\u{00A0}") . ' دج';
    }

    public const ROLES = [
        'admin' => 'المدير العام',
        'staff' => 'فريق الإدارة',
        'teacher' => 'أستاذ',
        'student' => 'تلميذ',
        'parent' => 'ولي أمر',
        'institution' => 'مدرسة أو أكاديمية',
    ];

    public const VERIFICATION = [
        'pending' => 'قيد المراجعة',
        'verified' => 'موثّق',
        'rejected' => 'مرفوض',
        'unverified' => 'غير موثّق',
    ];
}
