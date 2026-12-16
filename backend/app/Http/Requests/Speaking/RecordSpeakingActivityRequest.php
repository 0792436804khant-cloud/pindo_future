<?php

namespace App\Http\Requests\Speaking;

use Illuminate\Foundation\Http\FormRequest;

/** A batch of speaking time measured by the teacher's app (authorized by the controller's policy). */
class RecordSpeakingActivityRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'items' => ['required', 'array', 'min:1', 'max:50'],
            'items.*.student_id' => ['required', 'integer', 'min:1'],
            'items.*.seconds' => ['required', 'integer', 'min:0', 'max:600'],
        ];
    }
}
