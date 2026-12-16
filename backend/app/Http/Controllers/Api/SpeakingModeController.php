<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Concerns\AuthorizesClassroomParticipants;
use App\Http\Controllers\Controller;
use App\Http\Requests\Speaking\GrantSpeakingRequest;
use App\Http\Requests\Speaking\UpdateSpeakingModeRequest;
use App\Models\ClassroomSession;
use App\Models\User;
use App\Services\Streaming\SpeakingModeException;
use App\Services\Streaming\SpeakingModeService;
use App\Services\Streaming\StreamingNotConfiguredException;
use Closure;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

/**
 * Speaking mode endpoints. The teacher's ones are authorized by ClassroomSessionPolicy::manageSpeaking;
 * the student's sync only re-applies a grant the teacher already gave.
 */
class SpeakingModeController extends Controller
{
    use AuthorizesClassroomParticipants;

    public function __construct(private readonly SpeakingModeService $speaking) {}

    public function show(Request $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);

        return $this->ok($this->speaking->state($session));
    }

    public function update(UpdateSpeakingModeRequest $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);

        return $this->attempt(function () use ($request, $session) {
            $this->speaking->setEnabled($session, $request->boolean('enabled'), $request->user());

            return $this->speaking->state($session->refresh());
        });
    }

    public function grant(GrantSpeakingRequest $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);
        $student = User::findOrFail($request->integer('student_id'));

        return $this->attempt(function () use ($request, $session, $student) {
            $this->speaking->grant($session, $student, $request->user());

            return $this->speaking->state($session);
        });
    }

    public function revoke(Request $request, string $sessionId, int $studentId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);

        return $this->attempt(function () use ($request, $session, $studentId) {
            $this->speaking->revoke($session, $studentId, $request->user());

            return $this->speaking->state($session);
        });
    }

    public function openAll(Request $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);

        return $this->attempt(function () use ($request, $session) {
            $result = $this->speaking->openAll($session, $request->user());

            return $this->speaking->state($session) + ['opened' => $result['opened'], 'skipped' => $result['skipped']];
        });
    }

    public function closeAll(Request $request, string $sessionId): JsonResponse
    {
        $session = $this->managedSession($request, $sessionId);

        return $this->attempt(function () use ($request, $session) {
            $this->speaking->closeAll($session, $request->user());

            return $this->speaking->state($session);
        });
    }

    /** A student's app asks, after (re)connecting, to get back a microphone the teacher opened. */
    public function sync(Request $request, string $sessionId): JsonResponse
    {
        $session = ClassroomSession::bySessionId($sessionId)->firstOrFail();
        $this->authorizeSessionParticipant($session);

        $granted = $this->speaking->reapply($session, 'student_' . $request->user()->id);

        return $this->ok(['enabled' => $session->speakingModeEnabled(), 'granted' => $granted]);
    }

    private function managedSession(Request $request, string $sessionId): ClassroomSession
    {
        $session = ClassroomSession::bySessionId($sessionId)->firstOrFail();
        Gate::authorize('manageSpeaking', $session);

        return $session;
    }

    private function attempt(Closure $action): JsonResponse
    {
        try {
            return $this->ok($action());
        } catch (SpeakingModeException $e) {
            return response()->json(['status' => 'error', 'code' => $e->reason, 'message' => $e->getMessage()], $e->status);
        } catch (StreamingNotConfiguredException) {
            return response()->json(['status' => 'error', 'code' => 'not_configured', 'message' => 'خادم البث غير مهيأ.'], 503);
        }
    }

    private function ok(array $speaking): JsonResponse
    {
        return response()->json(['status' => 'success', 'speaking' => $speaking]);
    }
}
