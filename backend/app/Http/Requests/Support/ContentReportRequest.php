<?php

namespace App\Http\Requests\Support;

use App\Models\ContentReport;
use Illuminate\Foundation\Http\FormRequest;
use Illuminate\Validation\Rule;

/** Whether the reporter can see the message or session is checked in ContentReportService. */
class ContentReportRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'reported_user_id' => ['nullable', 'integer', 'exists:users,id'],
            'classroom_session_id' => ['nullable', 'integer', 'exists:classroom_sessions,id'],
            'classroom_message_id' => ['nullable', 'integer', 'exists:classroom_messages,id'],
            'cohort_chat_message_id' => ['nullable', 'integer', 'exists:cohort_chat_messages,id'],
            'reason' => ['required', 'string', Rule::in(array_keys(ContentReport::REASONS))],
            'details' => ['nullable', 'string', 'max:2000'],
        ];
    }

    public function messages(): array
    {
        return [
            'reported_user_id.*' => 'الحساب المُبلَّغ عنه غير موجود.',
            'classroom_session_id.*' => 'الحصة غير موجودة.',
            'classroom_message_id.*' => 'الرسالة لم تعد موجودة.',
            'cohort_chat_message_id.*' => 'الرسالة لم تعد موجودة.',
            'reason.*' => 'اختر سبب البلاغ.',
            'details.*' => 'التفاصيل طويلة جداً. الحد 2000 حرف.',
        ];
    }
}
