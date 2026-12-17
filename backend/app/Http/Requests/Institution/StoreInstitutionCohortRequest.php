<?php

namespace App\Http\Requests\Institution;

use App\Services\Cohorts\CohortCreationService;
use Illuminate\Foundation\Http\FormRequest;

class StoreInstitutionCohortRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('manageCohorts', $this->user()->ownedInstitution) ?? false;
    }

    /** The institution's track decides which fields are required (language and level, or field). */
    protected function prepareForValidation(): void
    {
        $institution = $this->user()?->ownedInstitution;
        if ($institution) {
            $this->merge(['track' => $institution->track()]);
        }
        if (! $this->filled('academic_level')) {
            $this->merge(['academic_level' => $this->input('cefr_level') ?: ($this->input('level_label') ?: 'كل المستويات')]);
        }
    }

    public function rules(): array
    {
        return CohortCreationService::rules() + [
            'teacher_id' => ['required', 'integer', 'exists:users,id'],
        ];
    }
}
