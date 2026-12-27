<?php

namespace App\Support;

use App\Models\StudyCohort;
use Illuminate\Validation\ValidationException;

/**
 * The offers of a cohort: live sessions alone, library alone, or both together. Each one is sold or
 * not (sells_*) and has its own price; a sold offer with price 0 is free. An offer that is not sold
 * keeps price 0. Extra sessions and courses are separate products with a price of their own.
 */
class CohortOffers
{
    /** Offer => [is it sold, its price]. */
    public const COLUMNS = [
        StudyCohort::PACKAGE_LIVE_ONLY => ['sells_live', 'live_sessions_price'],
        StudyCohort::PACKAGE_LIBRARY_ONLY => ['sells_library', 'library_price'],
        StudyCohort::PACKAGE_FULL_BUNDLE => ['sells_bundle', 'bundle_price'],
    ];

    public const FLAGS = ['sells_live', 'sells_library', 'sells_bundle'];

    private const PRICES = ['live_sessions_price', 'library_price', 'bundle_price'];

    /** How long a price the student was shown stays valid after the teacher changes it. */
    public const OLD_PRICE_HOURS = 72;

    public static function rules(): array
    {
        return array_fill_keys(self::FLAGS, ['sometimes', 'boolean']);
    }

    /** Keeps the offers coherent on every save, whichever app version sent the prices. */
    public static function sync(StudyCohort $cohort): void
    {
        $changed = fn (array $columns) => $cohort->isDirty($columns);
        $before = $cohort->exists ? self::snapshot($cohort, original: true) : null;

        if (! $cohort->offersAreExplicit && ! $changed(self::FLAGS)) {
            if (! $cohort->exists) {
                self::deriveFromPrices($cohort);
            } elseif ($changed([...self::PRICES, 'include_library'])) {
                self::followChangedPrices($cohort);
            } elseif ($changed(['monthly_price'])) {
                self::followSinglePrice($cohort);
            } else {
                return;
            }
        }

        foreach (self::COLUMNS as [$flag, $price]) {
            $cohort->{$flag} = (bool) $cohort->{$flag};
            $cohort->{$price} = $cohort->{$flag} ? max(0.0, (float) $cohort->{$price}) : 0.0;
        }

        // Read by app versions from before separate offers.
        $cohort->include_library = $cohort->sells_library || $cohort->sells_bundle;
        $cohort->monthly_price = $cohort->mainPrice();

        if ($before !== null && $before !== self::snapshot($cohort)) {
            $cohort->previous_offers = ['until' => now()->addHours(self::OLD_PRICE_HOURS)->toIso8601String(), 'prices' => $before];
        }
    }

    /** Fills a cohort from a validated form. A form that names its offers decides exactly what is sold. */
    public static function fill(StudyCohort $cohort, array $validated): StudyCohort
    {
        $cohort->offersAreExplicit = array_intersect(self::FLAGS, array_keys($validated)) !== [];
        $cohort->fill($validated);
        if ($cohort->offersAreExplicit) {
            self::assertSellable($cohort);
        }

        return $cohort;
    }

    /** @throws ValidationException when the offers sent by a form cannot be sold as they are */
    public static function assertSellable(StudyCohort $cohort): void
    {
        [$live, $library, $bundle] = [(float) $cohort->live_sessions_price, (float) $cohort->library_price, (float) $cohort->bundle_price];
        $error = match (true) {
            ! $cohort->sells_live && ! $cohort->sells_library && ! $cohort->sells_bundle => 'اختر عرضاً واحداً على الأقل: الحصص، المكتبة، أو الاثنين معاً.',
            $cohort->sells_bundle && ($cohort->sells_live && $bundle < $live || $cohort->sells_library && $bundle < $library) => 'سعر الباقة الكاملة لا يمكن أن يكون أقل من سعر الحصص وحدها أو المكتبة وحدها.',
            $cohort->sells_bundle && $cohort->sells_live && $cohort->sells_library && $bundle > $live + $library => 'سعر الباقة الكاملة أكبر من مجموع الحصص والمكتبة. خفّضه أو ساوِه بالمجموع.',
            default => null,
        };
        if ($error !== null) {
            throw ValidationException::withMessages(['offers' => $error]);
        }
    }

    /** @return array<string, float> sold offers and their prices */
    private static function snapshot(StudyCohort $cohort, bool $original = false): array
    {
        $prices = [];
        foreach (self::COLUMNS as $package => [$flag, $price]) {
            if ($original ? $cohort->getOriginal($flag) : $cohort->{$flag}) {
                $prices[$package] = (float) ($original ? $cohort->getOriginal($price) : $cohort->{$price});
            }
        }

        return $prices;
    }

    /** Apps from before separate offers send prices only: an offer with a price is sold. */
    private static function deriveFromPrices(StudyCohort $cohort): void
    {
        $offers = self::fromLegacyPrices(
            (float) $cohort->monthly_price,
            (float) $cohort->live_sessions_price,
            (float) $cohort->library_price,
            (float) $cohort->bundle_price,
            $cohort->include_library ?? true,
        );
        foreach ($offers as $column => $value) {
            $cohort->{$column} = $value;
        }
    }

    /** @return array<string, bool|float> */
    public static function fromLegacyPrices(float $monthly, float $live, float $library, float $bundle, bool $hasLibrary): array
    {
        $library = $hasLibrary ? $library : 0.0;
        if ($live <= 0 && $library <= 0 && $monthly <= 0) {
            $live = $bundle;   // only the bundle has a price: it is not free
        }
        if ($live <= 0) {
            $live = $library > 0 && $bundle > 0 ? max(0.0, round($bundle - $library, 2)) : ($library > 0 && $monthly <= $library ? 0.0 : $monthly);
        }
        $free = $live <= 0 && $library <= 0;

        return [
            'sells_live' => $free || $live > 0,
            'live_sessions_price' => $live,
            'sells_library' => $hasLibrary && ($free || $library > 0),
            'library_price' => $library,
            'sells_bundle' => $hasLibrary && ($free || $live > 0),
            'bundle_price' => $free ? 0.0 : ($bundle > 0 ? $bundle : $live + $library),
        ];
    }

    /** Prices changed one by one: a price turns its offer on, 0 turns it off. */
    private static function followChangedPrices(StudyCohort $cohort): void
    {
        foreach (self::COLUMNS as [$flag, $price]) {
            if ($cohort->isDirty($price)) {
                $cohort->{$flag} = (float) $cohort->{$price} > 0;
            }
        }
        if ($cohort->isDirty('include_library')) {
            $cohort->sells_library = $cohort->include_library && (float) $cohort->library_price > 0;
            $cohort->sells_bundle = $cohort->include_library && $cohort->sells_live;
            if ($cohort->sells_bundle && (float) $cohort->bundle_price <= 0) {
                $cohort->bundle_price = (float) $cohort->live_sessions_price + (float) $cohort->library_price;
            }
        }
        if (! $cohort->sells_live && ! $cohort->sells_library && ! $cohort->sells_bundle) {
            $cohort->sells_live = true;
            $cohort->sells_library = $cohort->sells_bundle = (bool) $cohort->include_library;
        }
    }

    /** Only the single monthly price was sent: it replaces every offer that had that price. */
    private static function followSinglePrice(StudyCohort $cohort): void
    {
        $old = (float) $cohort->getOriginal('monthly_price');
        foreach (self::COLUMNS as [$flag, $price]) {
            if ($cohort->{$flag} && abs((float) $cohort->{$price} - $old) < 0.01) {
                $cohort->{$price} = (float) $cohort->monthly_price;
            }
        }
    }
}
