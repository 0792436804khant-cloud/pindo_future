<?php

namespace App\Http\Requests\Institution;

use Illuminate\Foundation\Http\FormRequest;

/** Admin reject / suspend: the reason the owner will read. Permission is checked by the route. */
class InstitutionDecisionRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return ['reason' => ['required', 'string', 'min:5', 'max:1000']];
    }

    public function messages(): array
    {
        return ['reason.required' => 'اكتب السبب الذي سيصل إلى المؤسسة.', 'reason.min' => 'اكتب سبباً واضحاً (5 أحرف على الأقل).'];
    }
}
