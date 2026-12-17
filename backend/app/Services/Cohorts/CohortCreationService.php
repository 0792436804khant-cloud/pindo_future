<?php

namespace App\Services\Cohorts;

use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\CacheManagerService;
use App\Support\TeachingTracks;

/**
 * Creates a cohort from a validated form: a teacher's own cohort, or an institution's cohort
 * taught by one of its teachers. Prices are derived exactly as the teacher dashboard always did.
 */
class CohortCreationService
{
    /** Validation rules shared by every cohort form (teacher and institution). */
    public static function rules(): array
    {
        return [
            'name' => ['required', 'string', 'max:255'],
            'subject' => ['required', 'string', 'max:180'],
            'academic_level' => ['required', 'string', 'max:100'],
            'stream' => ['nullable', 'string', 'max:180'],
            'max_students' => ['nullable', 'integer', 'min:1', 'max:5000'],
            'monthly_price' => ['nullable', 'numeric', 'min:0'],
            'live_sessions_price' => ['nullable', 'numeric', 'min:0'],
            'library_price' => ['nullable', 'numeric', 'min:0'],
            'bundle_price' => ['nullable', 'numeric', 'min:0'],
            'include_library' => ['nullable', 'boolean'],
            'included_sessions_count' => ['nullable', 'integer', 'min:1', 'max:100'],
            'extra_sessions_count' => ['nullable', 'integer', 'min:0', 'max:50'],
            'extra_sessions_is_paid' => ['nullable', 'boolean'],
            'extra_session_price_dzd' => ['nullable', 'numeric', 'min:0'],
            'is_active' => ['nullable', 'boolean'],
            'schedule' => ['nullable', 'array'],
            'description' => ['nullable', 'string'],
        ] + TeachingTracks::rules();
    }

    /** Price and track columns a teacher may not change on an institution's cohort. */
    public const INSTITUTION_MANAGED_FIELDS = [
        'monthly_price', 'live_sessions_price', 'library_price', 'bundle_price', 'include_library',
        'included_sessions_count', 'extra_sessions_count', 'extra_sessions_is_paid', 'extra_session_price_dzd',
        'max_students', 'is_active', 'track', 'language', 'cefr_level', 'field', 'level_label',
    ];

    public function create(User $teacher, array $validated, ?Institution $institution = null): StudyCohort
    {
        $includeLibrary = (bool) ($validated['include_library'] ?? true);
        $extraSessionsIsPaid = (bool) ($validated['extra_sessions_is_paid'] ?? false);
        $livePrice = isset($validated['live_sessions_price'])
            ? (float) $validated['live_sessions_price']
            : (float) ($validated['monthly_price'] ?? 0.00);
        $libraryPrice = $includeLibrary ? (float) ($validated['library_price'] ?? 0.00) : 0.00;
        $bundlePrice = isset($validated['bundle_price'])
            ? (float) $validated['bundle_price']
            : ($livePrice + $libraryPrice > 0 ? $livePrice + $libraryPrice : (float) ($validated['monthly_price'] ?? 0.00));
        $primaryMonthlyPrice = isset($validated['monthly_price'])
            ? (float) $validated['monthly_price']
            : ($bundlePrice > 0 ? $bundlePrice : $livePrice);

        $cohort = $teacher->cohorts()->create([
            'name' => $validated['name'],
            'subject' => $validated['subject'],
            'academic_level' => $validated['academic_level'],
            'stream' => $validated['stream'] ?? null,
            'max_students' => $validated['max_students'] ?? 100,
            'enrolled_count' => 0,
            'monthly_price' => $primaryMonthlyPrice,
            'live_sessions_price' => $livePrice,
            'library_price' => $libraryPrice,
            'bundle_price' => $bundlePrice,
            'include_library' => $includeLibrary,
            'included_sessions_count' => (int) ($validated['included_sessions_count'] ?? 8),
            'extra_sessions_count' => (int) ($validated['extra_sessions_count'] ?? 0),
            'extra_sessions_is_paid' => $extraSessionsIsPaid,
            'extra_session_price_dzd' => $extraSessionsIsPaid ? (float) ($validated['extra_session_price_dzd'] ?? 0.00) : 0.00,
            'schedule' => $validated['schedule'] ?? [],
            'description' => $validated['description'] ?? null,
            'is_active' => $validated['is_active'] ?? true,
            'institution_id' => $institution?->id,
        ] + self::trackColumns($validated, $institution));

        app(CacheManagerService::class)->invalidateTeacher($teacher->id);

        return $cohort;
    }

    /**
     * Track columns from the form. An institution's cohort always follows the institution's track
     * (a language school teaches languages, an academy teaches its fields).
     */
    public static function trackColumns(array $validated, ?Institution $institution = null): array
    {
        $track = $institution?->track() ?? ($validated['track'] ?? TeachingTracks::SCHOOL);

        return [
            'track' => $track,
            'language' => $track === TeachingTracks::LANGUAGES ? ($validated['language'] ?? null) : null,
            'cefr_level' => $track === TeachingTracks::LANGUAGES ? ($validated['cefr_level'] ?? null) : null,
            'field' => $track === TeachingTracks::ACADEMY ? ($validated['field'] ?? null) : null,
            'level_label' => $track === TeachingTracks::SCHOOL ? null : ($validated['level_label'] ?? null),
        ];
    }
}
