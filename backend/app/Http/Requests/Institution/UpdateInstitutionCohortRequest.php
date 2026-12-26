<?php

namespace App\Http\Requests\Institution;

use App\Support\CohortOffers;
use App\Support\TeachingTracks;
use Illuminate\Foundation\Http\FormRequest;

class UpdateInstitutionCohortRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('manageCohorts', $this->user()->ownedInstitution) ?? false;
    }

    public function rules(): array
    {
        $track = $this->user()?->ownedInstitution?->track();

        return [
            'teacher_id' => ['sometimes', 'integer', 'exists:users,id'],
            'name' => ['sometimes', 'string', 'max:255'],
            'subject' => ['sometimes', 'string', 'max:180'],
            'academic_level' => ['sometimes', 'string', 'max:100'],
            'max_students' => ['sometimes', 'integer', 'min:1', 'max:5000'],
            'monthly_price' => ['sometimes', 'numeric', 'min:0'],
            'live_sessions_price' => ['sometimes', 'numeric', 'min:0'],
            'library_price' => ['sometimes', 'numeric', 'min:0'],
            'bundle_price' => ['sometimes', 'numeric', 'min:0'],
            'include_library' => ['sometimes', 'boolean'],
            'included_sessions_count' => ['sometimes', 'integer', 'min:1', 'max:100'],
            'extra_sessions_count' => ['sometimes', 'integer', 'min:0', 'max:50'],
            'extra_sessions_is_paid' => ['sometimes', 'boolean'],
            'extra_session_price_dzd' => ['sometimes', 'numeric', 'min:0'],
            'schedule' => ['nullable', 'array'],
            'is_active' => ['sometimes', 'boolean'],
            'description' => ['nullable', 'string'],
            'language' => [$track === TeachingTracks::LANGUAGES ? 'sometimes' : 'prohibited', 'string', 'in:' . implode(',', array_keys(TeachingTracks::LANGUAGES_TAUGHT))],
            'cefr_level' => [$track === TeachingTracks::LANGUAGES ? 'sometimes' : 'prohibited', 'string', 'in:' . implode(',', TeachingTracks::CEFR_LEVELS)],
            'field' => [$track === TeachingTracks::ACADEMY ? 'sometimes' : 'prohibited', 'string', 'in:' . implode(',', array_keys(TeachingTracks::ACADEMY_FIELDS))],
            'level_label' => ['nullable', 'string', 'max:60'],
        ] + CohortOffers::rules();
    }
}
