<?php

namespace App\Http\Requests\Profile;

use App\Models\ProfileStory;
use Illuminate\Validation\Rule;

class StoreProfileStoryRequest extends ProfileRequest
{
    protected function prepareForValidation(): void
    {
        if ($this->has('is_live_alert')) {
            $this->merge(['is_live_alert' => filter_var($this->input('is_live_alert'), FILTER_VALIDATE_BOOLEAN)]);
        }
    }

    public function rules(): array
    {
        $type = $this->input('media_type', ProfileStory::TYPE_TEXT);
        $fileRules = match ($type) {
            ProfileStory::TYPE_IMAGE => ['mimes:jpg,jpeg,png,webp,gif', 'max:8192'],
            ProfileStory::TYPE_VIDEO => ['mimes:mp4,webm,mov,qt', 'max:30720'],
            ProfileStory::TYPE_FILE => ['mimes:pdf,doc,docx,ppt,pptx,zip,jpg,jpeg,png', 'max:15360'],
            default => ['prohibited'],
        };

        return [
            'media_type' => ['required', 'string', Rule::in(ProfileStory::TYPES)],
            'media' => array_merge(['nullable', 'file'], $fileRules),
            'text' => ['nullable', 'string', 'max:1000'],
            'tag' => ['nullable', 'string', 'max:120'],
            'link_url' => ['nullable', 'url', 'max:500'],
            'link_title' => ['nullable', 'string', 'max:120'],
            'is_live_alert' => ['nullable', 'boolean'],
        ];
    }

    public function messages(): array
    {
        return [
            'media.mimes' => 'نوع الملف غير مدعوم لهذه الستوري.',
            'media.max' => 'الملف أكبر من المسموح (صورة 8 ميغا، فيديو 30 ميغا، ملف 15 ميغا).',
            'link_url.url' => 'الرابط غير صحيح.',
        ];
    }
}
