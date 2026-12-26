<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Services\Admin\PlatformSettings;
use App\Services\WebHandoffService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/**
 * Continue on the web: the app asks for a one-time code, opens the web app with it, and the web
 * app exchanges it for a session that lands the user on the subscription they chose.
 */
class WebHandoffController extends Controller
{
    public function store(Request $request, WebHandoffService $handoff, PlatformSettings $settings): JsonResponse
    {
        $user = $request->user();
        if (! $handoff->canHandOff($user)) {
            return response()->json(['status' => 'error', 'message' => 'هذا الحساب لا يحتاج إلى إكمال الاشتراك عبر الموقع.'], 403);
        }

        $intent = $request->validate([
            'cohort_id' => ['nullable', 'integer', 'exists:study_cohorts,id'],
            'session_id' => ['nullable', 'string', 'max:100', 'exists:classroom_sessions,session_id'],
            'course_id' => ['nullable', 'integer', 'exists:courses,id'],
            'cohort_name' => ['required', 'string', 'max:160'],
            'teacher_name' => ['required', 'string', 'max:160'],
            'subject' => ['required', 'string', 'max:160'],
            'package_name' => ['required', 'string', 'max:160'],
            'package_type' => ['nullable', 'string', 'max:40'],
            'price_dzd' => ['required', 'integer', 'min:0', 'max:10000000'],
            'live_price_dzd' => ['nullable', 'integer', 'min:0', 'max:10000000'],
            'library_price_dzd' => ['nullable', 'integer', 'min:0', 'max:10000000'],
            'included_sessions_count' => ['nullable', 'integer', 'min:0', 'max:200'],
            'is_quick_renewal' => ['nullable', 'boolean'],
        ]);

        return response()->json([
            'status' => 'success',
            'code' => $handoff->create($user, $intent),
            'expires_in' => WebHandoffService::TTL_MINUTES * 60,
            'review_eta_hours' => $settings->int('payments.review_eta_hours'),
        ]);
    }

    public function exchange(Request $request, WebHandoffService $handoff, PlatformSettings $settings): JsonResponse
    {
        $data = $request->validate(['code' => ['required', 'string', 'size:48']]);

        $result = $handoff->exchange($data['code']);
        if ($result === null) {
            return response()->json([
                'status' => 'error',
                'message' => 'انتهت صلاحية رابط الدخول. ارجع إلى التطبيق واضغط الزر مرة أخرى.',
            ], 403);
        }

        return response()->json([
            'status' => 'success',
            'user' => new UserResource($result['user']->load('roles.permissions')),
            'token' => $result['token'],
            'intent' => $result['intent'],
            'review_eta_hours' => $settings->int('payments.review_eta_hours'),
        ]);
    }
}
