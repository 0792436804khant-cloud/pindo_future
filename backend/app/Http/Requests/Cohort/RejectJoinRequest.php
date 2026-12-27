<?php

namespace App\Http\Requests\Cohort;

use App\Models\CohortJoinRequest;
use Illuminate\Foundation\Http\FormRequest;

/** Refuse a student who asked to enter a free cohort; the reason is optional and sent to them. */
class RejectJoinRequest extends FormRequest
{
    public function authorize(): bool
    {
        /** @var CohortJoinRequest $joinRequest */
        $joinRequest = $this->route('joinRequest');

        return $this->user()?->can('answerJoinRequests', $joinRequest->cohort) ?? false;
    }

    public function rules(): array
    {
        return ['reason' => ['nullable', 'string', 'max:300']];
    }

    public function messages(): array
    {
        return ['reason.max' => 'اكتب سبباً أقصر (300 حرف على الأكثر).'];
    }
}
