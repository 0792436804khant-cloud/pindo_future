<?php

namespace App\Http\Requests\Payment;

use App\Models\Role;
use App\Models\StudyCohort;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Validation\Rule;

/** A payment receipt for a cohort offer, an extra session or a course. */
class SubmitReceiptRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->role === Role::STUDENT;
    }

    protected function failedAuthorization(): void
    {
        throw new HttpResponseException(response()->json([
            'status' => 'error',
            'message' => 'فقط حسابات التلاميذ يمكنها إرسال وصولات الدفع',
        ], 403));
    }

    public function rules(): array
    {
        return [
            'receipt' => ['required', 'file', 'mimes:jpg,jpeg,png,webp,pdf', 'max:8192'],
            'payment_method' => ['required', 'string', Rule::in(['BaridiMob', 'CCP', 'CIB', 'Edahabia'])],
            'package_type' => ['nullable', 'string', Rule::in(StudyCohort::PACKAGES)],
            'tx_reference' => ['nullable', 'string', 'max:100'],
            'notes' => ['nullable', 'string', 'max:500'],
            'shown_price' => ['nullable', 'numeric', 'min:0', 'max:10000000'],
        ];
    }
}
