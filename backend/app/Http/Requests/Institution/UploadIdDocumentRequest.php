<?php

namespace App\Http\Requests\Institution;

use Illuminate\Foundation\Http\FormRequest;

class UploadIdDocumentRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('viewIdDocument', $this->user()->ownedInstitution) ?? false;
    }

    public function rules(): array
    {
        return [
            'document' => ['required', 'file', 'mimes:jpg,jpeg,png,webp,pdf', 'max:8192'],
        ];
    }

    public function messages(): array
    {
        return [
            'document.required' => 'أرفق صورة بطاقة هوية المالك.',
            'document.mimes' => 'الصيغ المقبولة: صورة (JPG أو PNG أو WEBP) أو PDF.',
            'document.max' => 'حجم الملف يجب ألا يتجاوز 8 ميغابايت.',
        ];
    }
}
