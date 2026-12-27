<?php

namespace App\Http\Requests\Support;

use App\Models\SupportCase;
use Illuminate\Validation\Rule;

/** A complaint about one receipt. */
class OpenComplaintRequest extends CaseMessageRequest
{
    public function rules(): array
    {
        return ['message' => ['required', 'string', 'min:5', 'max:2000'], 'reason' => ['required', 'string', Rule::in(array_keys(SupportCase::RECEIPT_REASONS))]] + parent::rules();
    }
}
