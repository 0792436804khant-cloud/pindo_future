<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\WebPushSubscriptionRequest;
use App\Services\Push\WebPushService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

/** Notifications on iPhone and in browsers while the app is closed. Everyone manages only their own. */
class WebPushController extends Controller
{
    public function __construct(private readonly WebPushService $push) {}

    /** The key a browser needs to accept messages from this server. */
    public function key(): JsonResponse
    {
        return response()->json(['public_key' => $this->push->publicKey()]);
    }

    public function store(WebPushSubscriptionRequest $request): JsonResponse
    {
        $this->push->subscribe(
            $request->user(),
            $request->validated('endpoint'),
            $request->validated('p256dh'),
            $request->validated('auth'),
        );

        return response()->json(['status' => 'success'], 201);
    }

    public function destroy(Request $request): JsonResponse
    {
        $validated = $request->validate(['endpoint' => ['required', 'string', 'max:2000']]);
        $this->push->unsubscribe($request->user(), $validated['endpoint']);

        return response()->json(['status' => 'success']);
    }
}
