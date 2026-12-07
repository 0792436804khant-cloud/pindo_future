<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\DeviceToken;
use App\Services\Push\FcmPushService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

/**
 * Registers the Firebase token of the device the user is signed in on, so notifications
 * reach the phone even when the app is closed. A token belongs to one user at a time.
 */
class DeviceTokenController extends Controller
{
    public function store(Request $request, FcmPushService $fcm): JsonResponse
    {
        $validated = $request->validate([
            'token' => ['required', 'string', 'min:20', 'max:512'],
            'platform' => ['sometimes', 'string', Rule::in(DeviceToken::PLATFORMS)],
        ]);

        // updateOrCreate on the token: if another account used this phone before, it moves to the current user.
        $device = DeviceToken::updateOrCreate(
            ['token' => $validated['token']],
            [
                'user_id' => $request->user()->id,
                'platform' => $validated['platform'] ?? DeviceToken::PLATFORM_ANDROID,
                'last_seen_at' => now(),
            ],
        );

        return response()->json([
            'status' => 'success',
            'device_id' => $device->id,
            'push_enabled' => $fcm->isConfigured(),
        ], 201);
    }

    /**
     * Called on logout so the phone stops receiving this account's notifications.
     */
    public function destroy(Request $request): JsonResponse
    {
        $validated = $request->validate([
            'token' => ['required', 'string', 'max:512'],
        ]);

        DeviceToken::where('token', $validated['token'])
            ->where('user_id', $request->user()->id)
            ->delete();

        return response()->json(['status' => 'success']);
    }
}
