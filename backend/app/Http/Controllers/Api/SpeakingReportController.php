<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Speaking\RecordSpeakingActivityRequest;
use App\Models\ClassroomSession;
use App\Models\StudyCohort;
use App\Services\Streaming\SpeakingReportService;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Gate;

/** Speaking mode reports for the teacher: who spoke, and for how long. */
class SpeakingReportController extends Controller
{
    public function __construct(private readonly SpeakingReportService $reports) {}

    /** Speaking time measured by the teacher's app during the class. */
    public function activity(RecordSpeakingActivityRequest $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($sessionId);
        $updated = $this->reports->recordActivity($session, $request->validated('items'));

        return response()->json(['status' => 'success', 'updated' => $updated]);
    }

    public function session(string $sessionId): JsonResponse
    {
        $session = $this->managedSession($sessionId);

        return response()->json(['status' => 'success', 'report' => $this->reports->sessionReport($session)]);
    }

    public function cohort(int $cohortId): JsonResponse
    {
        $cohort = StudyCohort::findOrFail($cohortId);
        Gate::authorize('viewSpeakingReport', $cohort);

        return response()->json(['status' => 'success', 'report' => $this->reports->cohortReport($cohort)]);
    }

    private function managedSession(string $sessionId): ClassroomSession
    {
        $session = ClassroomSession::bySessionId($sessionId)->firstOrFail();
        Gate::authorize('manageSpeaking', $session);

        return $session;
    }
}
