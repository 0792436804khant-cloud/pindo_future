<?php

namespace App\Http\Requests\Support;

use App\Models\SupportCase;
use Illuminate\Validation\Rule;

/** A question to the support team, not about one receipt. */
class OpenSupportCaseRequest extends CaseMessageRequest
{
    public function rules(): array
    {
        return ['message' => ['required', 'string', 'min:5', 'max:2000'], 'category' => ['required', 'string', Rule::in(array_keys(SupportCase::SUPPORT_REASONS))]] + parent::rules();
    }
}
