<?php

namespace App\Http\Controllers\Api\Webhooks;

use App\Http\Controllers\Controller;
use App\Services\Admin\LiveOpsService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use InvalidArgumentException;

/**
 * POST /api/v1/webhooks/livekit — configure this URL in LiveKit Cloud (Settings → Webhooks).
 * Our own servers send theirs here too, each signed with its own key. Anything unsigned or tampered with is refused.
 */
class LiveKitWebhookController extends Controller
{
    public function __invoke(Request $request, LiveOpsService $liveOps): JsonResponse
    {
        try {
            $event = $liveOps->verifyWebhook($request->getContent(), $request->header('Authorization'));
        } catch (InvalidArgumentException $e) {
            Log::notice('LiveKit webhook refused: ' . $e->getMessage());

            return response()->json(['status' => 'error', 'message' => 'invalid signature'], 401);
        }

        $liveOps->recordEvent($event, $liveOps->webhookApiKey($request->header('Authorization')));

        return response()->json(['status' => 'ok']);
    }
}
