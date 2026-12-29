<?php

namespace App\Http\Requests\Teacher;

use App\Models\Role;
use App\Models\TeacherVerification;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/** The phone number, and who the teacher is. Each one is saved on its own. */
class VerificationDetailsRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->role === Role::TEACHER;
    }

    protected function prepareForValidation(): void
    {
        if ($this->has('phone')) {
            $digits = strtr((string) $this->input('phone'), array_combine(
                ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'], array_map('strval', range(0, 9))));
            $this->merge(['phone' => preg_replace('/[\s.\-()\x{200E}\x{200F}]+/u', '', $digits)]);
        }
    }

    public function rules(): array
    {
        return [
            'phone' => ['sometimes', 'required', 'string', 'regex:/^(0[5-7]\d{8}|0[2-4]\d{7}|(\+|00)[1-9]\d{7,13})$/'],
            'kind' => ['required_without:phone', 'string', Rule::in(array_keys(TeacherVerification::KINDS))],
            'kind_details' => ['nullable', 'required_if:kind,other', 'string', 'max:200'],
        ];
    }

    public function messages(): array
    {
        return [
            'phone.*' => 'اكتب رقم هاتف صحيحاً، مثل 0550123456.',
            'kind.*' => 'اختر ما يناسبك من القائمة.',
            'kind_details.required_if' => 'اكتب لنا من أنت في جملة قصيرة.',
            'kind_details.max' => 'اختصر في 200 حرف.',
        ];
    }
}
