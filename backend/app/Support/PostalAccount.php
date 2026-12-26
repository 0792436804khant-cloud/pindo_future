<?php

namespace App\Support;

/**
 * Algerian account numbers as people type them: a 20-digit RIP, or a CCP number with or without
 * its key. The RIP key rule matches the published examples but is not an official document, so a
 * wrong key is a sign of a typing mistake to look at, never a reason to refuse a receipt.
 */
final class PostalAccount
{
    private const POSTAL_PREFIX = '00799999';

    private function __construct(
        /** 20 digits (RIP), or 10 digits (CCP). */
        public readonly string $number,
        /** The CCP number inside it; null for an account of another bank. */
        public readonly ?string $ccp,
        /** Null when there is no key to check. */
        public readonly ?bool $keyMatches,
    ) {}

    /** Null when it cannot be an account number: digits are missing or there are too many. */
    public static function parse(?string $typed): ?self
    {
        $digits = self::digits($typed);
        $length = strlen($digits);

        if ($length === 20) {
            $postal = str_starts_with($digits, '007');

            return new self($digits, $postal ? substr($digits, 8, 10) : null, $postal ? self::ripOf(substr($digits, 8, 10)) === $digits : null);
        }
        if ($length < 5 || $length > 12) {
            return null;
        }

        // The CCP number followed by its two-digit key: 11 or 12 digits, or written apart («41475368 76»).
        $keyApart = preg_match('/^\D*\d{3,10}\D+\d{2}\D*$/', self::latin((string) $typed)) === 1;
        $ccp = str_pad($length > 10 || $keyApart ? substr($digits, 0, -2) : $digits, 10, '0', STR_PAD_LEFT);

        return new self($ccp, $ccp, null);
    }

    /** The full RIP of a CCP number. */
    public static function ripOf(string $ccp): string
    {
        $ccp = str_pad($ccp, 10, '0', STR_PAD_LEFT);
        $rest = ((int) $ccp * 100) % 97 + 85;

        return self::POSTAL_PREFIX . $ccp . str_pad((string) (97 - ($rest >= 97 ? $rest - 97 : $rest)), 2, '0', STR_PAD_LEFT);
    }

    /** 007 99999 0041475368 76 */
    public static function format(string $number): string
    {
        return strlen($number) === 20
            ? implode(' ', [substr($number, 0, 3), substr($number, 3, 5), substr($number, 8, 10), substr($number, 18, 2)])
            : $number;
    }

    /** The digits only, whatever keyboard they were typed with. */
    public static function digits(?string $typed): string
    {
        return preg_replace('/[^0-9]/', '', self::latin((string) $typed));
    }

    public static function latin(string $text): string
    {
        return strtr($text, array_combine(
            ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩', '۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'],
            array_merge(range(0, 9), range(0, 9)),
        ));
    }
}
