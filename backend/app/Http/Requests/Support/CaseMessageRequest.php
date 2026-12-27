<?php

namespace App\Http\Requests\Support;

use Illuminate\Contracts\Validation\Validator;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Http\Exceptions\HttpResponseException;

/** A message to the administration, with an optional picture. */
class CaseMessageRequest extends FormRequest
{
    /** Who owns the conversation or the order is checked in the controller, which loads it. */
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'message' => ['nullable', 'required_without:image', 'string', 'max:2000'],
            'image' => ['nullable', 'file', 'mimes:jpg,jpeg,png,webp', 'max:8192'],
        ];
    }

    public function messages(): array
    {
        return [
            'message.required_without' => 'اكتب رسالة أو أرفق صورة.',
            'message.required' => 'اشرح المشكلة.',
            'message.min' => 'اشرح المشكلة بجملة واضحة.',
            'message.max' => 'الرسالة طويلة جداً. الحد 2000 حرف.',
            'image.max' => 'الصورة كبيرة. الحد الأقصى 8 ميغابايت.',
            'image.*' => 'الصورة يجب أن تكون JPG أو PNG أو WEBP.',
            'reason.*' => 'اختر سبب الشكوى.',
            'category.*' => 'اختر نوع المشكلة.',
        ];
    }

    protected function failedValidation(Validator $validator): void
    {
        throw new HttpResponseException(response()->json([
            'status' => 'error',
            'message' => $validator->errors()->first(),
            'errors' => $validator->errors(),
        ], 422));
    }
}
