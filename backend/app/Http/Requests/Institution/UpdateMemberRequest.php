<?php

namespace App\Http\Requests\Institution;

use App\Models\InstitutionMember;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class UpdateMemberRequest extends FormRequest
{
    /** Only the owner names or removes managers. */
    public function authorize(): bool
    {
        return $this->user()?->can('manageManagers', $this->user()->ownedInstitution) ?? false;
    }

    public function rules(): array
    {
        return ['role' => ['required', 'string', Rule::in(InstitutionMember::ROLES)]];
    }
}
