<?php

namespace App\Http\Requests\Profile;

use App\Models\ProfileItem;
use Illuminate\Validation\Rule;

class StoreProfileItemRequest extends ProfileRequest
{
    protected function prepareForValidation(): void
    {
        if ($this->has('is_current')) {
            $this->merge(['is_current' => filter_var($this->input('is_current'), FILTER_VALIDATE_BOOLEAN)]);
        }
    }

    public function rules(): array
    {
        $kind = $this->input('kind');

        $byKind = match ($kind) {
            ProfileItem::KIND_WORKPLACE => [
                'name' => ['required', 'string', 'max:120'],
                'type' => ['nullable', 'string', 'max:80'],
                'wilaya' => ['nullable', 'string', 'max:80'],
                'role' => ['nullable', 'string', 'max:80'],
                'period' => ['nullable', 'string', 'max:80'],
                'is_current' => ['nullable', 'boolean'],
            ],
            ProfileItem::KIND_STUDENT_RESULT => [
                'student_name' => ['required', 'string', 'max:100'],
                'exam' => ['required', 'string', 'max:100'],
                'stream' => ['nullable', 'string', 'max:100'],
                'mark' => ['nullable', 'numeric', 'min:0', 'max:100'],
                'general_average' => ['nullable', 'numeric', 'min:0', 'max:100'],
                'grade_label' => ['nullable', 'string', 'max:40'],
                'appreciation' => ['nullable', 'string', 'max:60'],
                'wilaya' => ['nullable', 'string', 'max:80'],
                'school' => ['nullable', 'string', 'max:120'],
                'testimonial' => ['nullable', 'string', 'max:600'],
                'photos' => ['nullable', 'array', 'max:' . ProfileItem::MAX_PHOTOS],
                'photos.*' => ['file', 'mimes:jpg,jpeg,png,webp', 'max:8192'],
            ],
            ProfileItem::KIND_COHORT_SCHEDULE => [
                'cohort_name' => ['required', 'string', 'max:120'],
                'subject' => ['nullable', 'string', 'max:120'],
                'level_and_stream' => ['nullable', 'string', 'max:120'],
                'days_and_times' => ['nullable', 'string', 'max:160'],
                'location' => ['nullable', 'string', 'max:120'],
                'enrolled_count' => ['nullable', 'integer', 'min:0', 'max:100000'],
                'max_capacity' => ['nullable', 'integer', 'min:0', 'max:100000'],
                'monthly_price' => ['nullable', 'numeric', 'min:0'],
                'status' => ['nullable', 'string', 'max:60'],
            ],
            ProfileItem::KIND_GALLERY => [
                'caption' => ['nullable', 'string', 'max:200'],
                'media' => ['required', 'file', 'mimes:jpg,jpeg,png,webp,pdf', 'max:10240'],
            ],
            default => [],
        };

        return ['kind' => ['required', 'string', Rule::in(ProfileItem::KINDS)]] + $byKind
            + ['media' => ['prohibited'], 'photos' => ['prohibited']];
    }

    public function messages(): array
    {
        return [
            'name.required' => 'اكتب اسم مكان العمل.',
            'student_name.required' => 'اكتب اسم التلميذ.',
            'exam.required' => 'اكتب الامتحان أو الشهادة.',
            'cohort_name.required' => 'اكتب اسم الفوج.',
            'media.required' => 'اختر الصورة أو الملف.',
            'media.mimes' => 'الملف يجب أن يكون صورة أو PDF.',
            'media.max' => 'حجم الملف يجب ألا يتجاوز 10 ميغا.',
            'photos.max' => 'يمكن إضافة ' . ProfileItem::MAX_PHOTOS . ' صور على الأكثر.',
            'photos.*.mimes' => 'الصور يجب أن تكون JPG أو PNG أو WEBP.',
            'photos.*.max' => 'حجم الصورة يجب ألا يتجاوز 8 ميغا.',
            'photos.prohibited' => 'الصور المتعددة متاحة لنتائج الطلاب فقط.',
        ];
    }
}
