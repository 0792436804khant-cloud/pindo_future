<?php

namespace App\Http\Requests\Teacher;

use App\Models\Role;
use App\Models\TeacherVerification;
use App\Services\Teachers\TeacherVerificationService;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

class VerificationDocumentRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->role === Role::TEACHER;
    }

    public function rules(): array
    {
        $types = $this->route('slot') === TeacherVerificationService::SLOT_ID ? TeacherVerification::ID_TYPES : TeacherVerification::PROOF_TYPES;

        return [
            'type' => ['required', 'string', Rule::in(array_keys($types))],
            'document' => ['required', 'file', 'mimes:jpg,jpeg,png,webp,pdf', 'max:8192'],
        ];
    }

    public function messages(): array
    {
        return [
            'type.*' => 'اختر نوع الوثيقة.',
            'document.required' => 'أرفق صورة الوثيقة.',
            'document.max' => 'حجم الملف يجب ألا يتجاوز 8 ميغابايت.',
            'document.*' => 'الصيغ المقبولة: صورة (JPG أو PNG أو WEBP) أو PDF.',
        ];
    }
}
