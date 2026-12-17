<?php

namespace App\Http\Requests\Institution;

use Illuminate\Foundation\Http\FormRequest;

class UpdateInstitutionRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('update', $this->user()->ownedInstitution) ?? false;
    }

    public function rules(): array
    {
        return [
            'name' => ['sometimes', 'string', 'min:2', 'max:120'],
            'description' => ['nullable', 'string', 'max:2000'],
            'wilaya' => ['nullable', 'integer', 'min:1', 'max:69'],
            'city' => ['nullable', 'string', 'max:80'],
            'phone' => ['nullable', 'string', 'min:8', 'max:25'],
        ];
    }
}
