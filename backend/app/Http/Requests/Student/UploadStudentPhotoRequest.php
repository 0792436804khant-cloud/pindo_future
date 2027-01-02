<?php

namespace App\Http\Requests\Student;

use App\Models\Role;
use Illuminate\Foundation\Http\FormRequest;

class UploadStudentPhotoRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user()?->role === Role::STUDENT;
    }

    public function rules(): array
    {
        return ['image' => ['required', 'file', 'mimes:jpg,jpeg,png,webp', 'max:6144']];
    }

    public function messages(): array
    {
        return [
            'image.required' => 'اختر صورة.',
            'image.mimes' => 'الصورة يجب أن تكون JPG أو PNG أو WebP.',
            'image.max' => 'حجم الصورة يجب ألا يتجاوز 6 ميغا.',
            'image.uploaded' => 'تعذر رفع الصورة. اختر صورة أصغر من 6 ميغا.',
        ];
    }
}
