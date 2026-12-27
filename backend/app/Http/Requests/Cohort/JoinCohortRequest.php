<?php

namespace App\Http\Requests\Cohort;

use App\Models\Role;
use App\Models\StudyCohort;
use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/** A student asks to enter a free cohort. */
class JoinCohortRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->role === Role::STUDENT;
    }

    protected function failedAuthorization(): void
    {
        throw new AuthorizationException('فقط حسابات التلاميذ يمكنها الانضمام إلى الأفواج التعليمية');
    }

    public function rules(): array
    {
        return [
            'package_type' => ['nullable', 'string', Rule::in(StudyCohort::PACKAGES)],
            'message' => ['nullable', 'string', 'max:300'],
            // Sent by apps that know the answer comes later.
            'by_request' => ['nullable', 'boolean'],
        ];
    }

    public function messages(): array
    {
        return ['message.max' => 'اكتب تعريفاً أقصر (300 حرف على الأكثر).'];
    }
}
