<?php

namespace App\Http\Requests\Auth;

use Illuminate\Foundation\Http\FormRequest;

class ResetPasswordRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'email' => ['required', 'string', 'email', 'max:255'],
            'code' => ['required', 'string', 'regex:/^[0-9]{6}$/'],
            'password' => ['required', 'string', 'min:8', 'max:255', 'confirmed'],
        ];
    }

    public function messages(): array
    {
        return [
            'email.*' => 'أدخل بريداً إلكترونياً صحيحاً.',
            'code.*' => 'الرمز مكوّن من 6 أرقام.',
            'password.confirmed' => 'كلمتا السر غير متطابقتين.',
            'password.*' => 'كلمة السر 8 أحرف على الأقل.',
        ];
    }
}
