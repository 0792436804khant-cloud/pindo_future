<?php

namespace App\Http\Requests;

use App\Services\Search\SearchService;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/** Public: only what the public pages already show can be found. */
class SearchRequest extends FormRequest
{
    public function authorize(): bool
    {
        return true;
    }

    public function rules(): array
    {
        return [
            'q' => ['nullable', 'string', 'max:100'],
            'type' => ['nullable', 'string', Rule::in(SearchService::TYPES)],
            'limit' => ['nullable', 'integer', 'min:1', 'max:' . SearchService::MAX_LIMIT],
            'offset' => ['nullable', 'integer', 'min:0', 'max:5000'],
        ];
    }

    public function messages(): array
    {
        return ['q.*' => 'نص البحث طويل جداً.', 'type.*' => 'نوع البحث غير معروف.', 'limit.*' => 'عدد النتائج غير صحيح.', 'offset.*' => 'عدد النتائج غير صحيح.'];
    }
}
