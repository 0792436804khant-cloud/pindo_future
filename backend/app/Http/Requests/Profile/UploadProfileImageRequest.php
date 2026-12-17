<?php

namespace App\Http\Requests\Profile;

class UploadProfileImageRequest extends ProfileRequest
{
    public function rules(): array
    {
        return [
            'slot' => ['required', 'string', 'in:avatar,cover'],
            'image' => ['required', 'file', 'mimes:jpg,jpeg,png,webp', 'max:6144'],
        ];
    }

    public function messages(): array
    {
        return [
            'image.required' => 'اختر صورة.',
            'image.mimes' => 'الصورة يجب أن تكون JPG أو PNG أو WebP.',
            'image.max' => 'حجم الصورة يجب ألا يتجاوز 6 ميغا.',
        ];
    }
}
