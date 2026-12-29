<?php

namespace App\Http\Requests;

use App\Services\Push\WebPushCrypto;
use App\Services\Push\WebPushService;
use Illuminate\Foundation\Http\FormRequest;

class WebPushSubscriptionRequest extends FormRequest
{
    public function authorize(): bool
    {
        return $this->user() !== null;
    }

    public function rules(): array
    {
        return [
            'endpoint' => ['required', 'string', 'max:2000', function (string $attribute, mixed $value, \Closure $fail) {
                if (! is_string($value) || ! WebPushService::isPushService($value)) {
                    $fail('عنوان الإشعارات غير صالح.');
                }
            }],
            'p256dh' => ['required', 'string', 'max:120', function (string $attribute, mixed $value, \Closure $fail) {
                if (! is_string($value) || ! WebPushCrypto::isValidPublicKey($value)) {
                    $fail('مفتاح الإشعارات غير صالح.');
                }
            }],
            'auth' => ['required', 'string', 'max:40', function (string $attribute, mixed $value, \Closure $fail) {
                if (! is_string($value) || strlen(WebPushCrypto::decode($value)) !== 16) {
                    $fail('مفتاح الإشعارات غير صالح.');
                }
            }],
        ];
    }
}
