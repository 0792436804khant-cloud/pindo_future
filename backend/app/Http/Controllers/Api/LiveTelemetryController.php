<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Concerns\AuthorizesClassroomParticipants;
use App\Http\Controllers\Controller;
use App\Http\Requests\Live\StoreLiveTelemetryRequest;
use App\Models\ClassroomSession;
use App\Services\Streaming\LiveQualityService;
use Illuminate\Http\JsonResponse;

class LiveTelemetryController extends Controller
{
    use AuthorizesClassroomParticipants;

    /** POST /api/v1/live/telemetry: a batch of quality samples measured by the app in a live class. */
    public function store(StoreLiveTelemetryRequest $request, LiveQualityService $quality): JsonResponse
    {
        $session = ClassroomSession::bySessionId($request->validated('session_id'))->first();
        if (! $session) {
            return response()->json(['status' => 'error', 'message' => 'Classroom session not found.'], 404);
        }

        $this->authorizeSessionParticipant($session);

        // Switched off during the class: the app reads this answer and stops measuring.
        $enabled = $quality->isEnabledFor($request->user()) && $quality->acceptsSamples($session);
        $stored = $enabled
            ? $quality->store($session, $request->user(), $request->validated('platform'), $request->validated('samples'))
            : 0;

        return response()->json(['status' => 'success', 'enabled' => $enabled, 'stored' => $stored], 202);
    }
}
