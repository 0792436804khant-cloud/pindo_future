<?php

namespace App\Http\Requests\Payment;

use App\Models\Role;
use App\Models\StudyCohort;
use App\Services\Payments\PlatformAccount;
use App\Support\PostalAccount;
use Closure;
use Illuminate\Contracts\Validation\Validator;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Validation\Rule;

/**
 * A payment receipt for a cohort offer, an extra session or a course. The transfer details are
 * optional here because older apps do not send them; the current app asks the student for them.
 */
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

    /** One clear sentence in Arabic: the app shows it as it is. */
    protected function failedValidation(Validator $validator): void
    {
        throw new HttpResponseException(response()->json([
            'status' => 'error',
            'message' => $validator->errors()->first(),
            'errors' => $validator->errors(),
        ], 422));
    }

    protected function prepareForValidation(): void
    {
        foreach (['tx_reference', 'paid_amount', 'transfer_date'] as $field) {
            if (is_string($this->input($field))) {
                $this->merge([$field => PostalAccount::latin($this->input($field))]);
            }
        }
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
            'sender_account' => ['nullable', 'string', 'max:60', $this->senderAccountRule()],
            'sender_name' => ['nullable', 'string', 'max:120'],
            'paid_amount' => ['nullable', 'numeric', 'min:1', 'max:10000000'],
            'transfer_date' => ['nullable', 'date_format:Y-m-d', 'after:' . now()->subYear()->toDateString(), 'before_or_equal:' . now('Africa/Algiers')->toDateString()],
            'destination_account' => ['nullable', 'string', 'regex:/^[0-9]{20}$/'],
        ];
    }

    private function senderAccountRule(): Closure
    {
        return function (string $attribute, mixed $value, Closure $fail) {
            $account = PostalAccount::parse((string) $value);
            if (! $account) {
                $fail('رقم حساب المرسل غير كامل: رقم RIP فيه 20 رقماً، ورقم CCP لا يزيد عن 10 أرقام ومعه المفتاح.');
            } elseif ($account->ccp !== null && $account->ccp === app(PlatformAccount::class)->current()['ccp_number']) {
                $fail('كتبت رقم حساب المنصة. اكتب رقم الحساب الذي خرج منه المال.');
            }
        };
    }

    public function messages(): array
    {
        return [
            'receipt.required' => 'أرفق صورة الوصل أولاً.',
            'receipt.file' => 'لم يصل ملف الوصل كاملاً. أعد إرساله.',
            'receipt.uploaded' => 'لم يصل ملف الوصل كاملاً. أعد إرساله.',
            'receipt.mimes' => 'الوصل صورة (JPG أو PNG أو WEBP) أو ملف PDF.',
            'receipt.max' => 'ملف الوصل كبير. الحد الأقصى 8 ميغابايت.',
            'tx_reference.max' => 'رقم العملية طويل جداً. اكتبه كما هو على الوصل.',
            'sender_account.max' => 'رقم حساب المرسل طويل جداً.',
            'sender_name.max' => 'اسم المرسل طويل جداً.',
            'paid_amount.*' => 'اكتب المبلغ المدفوع بالأرقام كما هو على الوصل.',
            'transfer_date.before_or_equal' => 'تاريخ التحويل لم يأت بعد. راجعه.',
            'transfer_date.*' => 'تاريخ التحويل غير صحيح. راجعه.',
            'notes.*' => 'الملاحظة طويلة جداً.',
        ] + array_fill_keys(
            ['payment_method.*', 'package_type.*', 'shown_price.*', 'destination_account.*'],
            'في الطلب معلومة غير صحيحة. حدّث التطبيق ثم أعد المحاولة.',
        );
    }
}
