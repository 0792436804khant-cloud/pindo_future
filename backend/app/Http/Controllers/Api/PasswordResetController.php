<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Auth\ForgotPasswordRequest;
use App\Http\Requests\Auth\ResetPasswordRequest;
use App\Services\Auth\PasswordResetService;
use Illuminate\Http\JsonResponse;

class PasswordResetController extends Controller
{
    public function __construct(private readonly PasswordResetService $resets) {}

    /** Always the same answer, so nobody learns which addresses have an account. */
    public function send(ForgotPasswordRequest $request): JsonResponse
    {
        if (! $this->resets->isAvailable()) {
            return response()->json([
                'status' => 'error',
                'message' => 'استرجاع كلمة السر بالبريد غير متاح حالياً. تواصل مع إدارة المنصة لتغييرها.',
            ], 503);
        }

        $this->resets->sendCode($request->validated('email'));

        return response()->json([
            'status' => 'success',
            'message' => 'إن كان هذا البريد مسجلاً عندنا فسيصلك رمز من 6 أرقام خلال دقائق. تفقد أيضاً الرسائل غير المرغوبة (Spam).',
        ]);
    }

    public function reset(ResetPasswordRequest $request): JsonResponse
    {
        $data = $request->validated();
        if (! $this->resets->reset($data['email'], $data['code'], $data['password'])) {
            $message = 'الرمز غير صحيح أو انتهت صلاحيته. تأكد منه أو اطلب رمزاً جديداً.';

            return response()->json(['status' => 'error', 'message' => $message, 'errors' => ['code' => [$message]]], 422);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم تغيير كلمة السر. ادخل الآن بكلمة السر الجديدة.',
        ]);
    }
}
