<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Resources\UserResource;
use App\Models\ImpersonationSession;
use App\Services\Admin\ImpersonationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** The web app trades the one-time impersonation code for a 15-minute read-only token. */
class ImpersonationController extends Controller
{
    public function exchange(Request $request, ImpersonationService $impersonation): JsonResponse
    {
        $validated = $request->validate(['code' => ['required', 'string', 'size:48']]);
        $result = $impersonation->exchange($validated['code']);

        return response()->json([
            'status' => 'success',
            'token' => $result['token'],
            'user' => new UserResource($result['user']->load('roles.permissions')),
            'impersonation' => [
                'expires_at' => $result['expires_at'],
                'admin_name' => $result['admin_name'],
                'read_only' => true,
            ],
        ]);
    }

    /** Ends the impersonation from the banner ("خروج"). */
    public function end(Request $request, ImpersonationService $impersonation): JsonResponse
    {
        $token = $request->user()->currentAccessToken();
        if (ImpersonationService::isImpersonationToken($token)) {
            $session = ImpersonationSession::where('token_id', $token->id)->first();
            if ($session) {
                $impersonation->end($session);
            } else {
                $token->delete();
            }
        }

        return response()->json(['status' => 'success']);
    }
}
