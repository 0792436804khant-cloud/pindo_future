<?php

namespace App\Http\Requests\Cohort;

use Illuminate\Foundation\Http\FormRequest;

/** The owner of a cohort asks the administration to open it for free, with an explanation. */
class FreeReviewRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->can('manageFree', $this->route('cohort')) ?? false;
    }

    public function rules(): array
    {
        return ['note' => ['nullable', 'string', 'max:1000']];
    }

    public function messages(): array
    {
        return ['note.max' => 'اكتب توضيحاً أقصر (1000 حرف على الأكثر).'];
    }
}
