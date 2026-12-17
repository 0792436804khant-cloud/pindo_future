<?php

namespace App\Http\Requests\Institution;

use App\Models\InstitutionMember;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class InviteMemberRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('manageMembers', $this->user()->ownedInstitution) ?? false;
    }

    public function rules(): array
    {
        return [
            'identifier' => ['required', 'string', 'min:3', 'max:255'],
            'role' => ['sometimes', 'string', Rule::in(InstitutionMember::ROLES)],
        ];
    }

    public function messages(): array
    {
        return ['identifier.required' => 'اكتب بريد الأستاذ أو رمزه.'];
    }
}
