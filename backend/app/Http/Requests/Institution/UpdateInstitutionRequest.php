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
            'headline' => ['nullable', 'string', 'max:160'],
            'specialties' => ['nullable', 'array', 'max:' . \App\Services\Institutions\InstitutionService::MAX_SPECIALTIES],
            'specialties.*' => ['nullable', 'string', 'min:2', 'max:60'],
            'years_of_experience' => ['nullable', 'integer', 'min:0', 'max:150'],
            'address' => ['nullable', 'string', 'max:255'],
            'website_url' => ['nullable', 'url', 'max:255'],
            'facebook_url' => ['nullable', 'url', 'max:255'],
            'instagram_url' => ['nullable', 'url', 'max:255'],
            'youtube_url' => ['nullable', 'url', 'max:255'],
            'telegram_url' => ['nullable', 'url', 'max:255'],
        ];
    }

    public function messages(): array
    {
        return [
            'specialties.max' => 'يمكنك إضافة :max تخصصاً على الأكثر.',
            'specialties.*.min' => 'اسم التخصص قصير جداً.',
            'specialties.*.max' => 'اسم التخصص طويل جداً (60 حرفاً على الأكثر).',
        ];
    }
}
