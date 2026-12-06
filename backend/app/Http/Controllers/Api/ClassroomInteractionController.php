<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomMessage;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\CreditLedger;
use App\Models\Enrollment;
use App\Models\Role;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;

class ClassroomInteractionController extends Controller
{
    /**
     * Protect minor students inside cohort/course sessions: block un-enrolled strangers from reading or posting chat.
     */
    private function authorizeSessionParticipant(ClassroomSession $session): void
    {
        $user = Auth::user();
        if (! $user) {
            abort(401, 'Authentication required.');
        }

        if ($user->id === $session->user_id || $user->hasRole(Role::ADMIN)) {
            return;
        }

        if ($session->cohort_id) {
            $isMember = CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $user->id)
                ->where('status', 'active')
                ->exists();
            $hasCreditUsage = CreditLedger::where('student_id', $user->id)
                ->where('classroom_session_id', $session->id)
                ->exists();

            abort_unless(
                $isMember || $hasCreditUsage,
                403,
                'غير مصرح لك بدخول محادثة أو حضور هذه الحصة لعدم وجود اشتراك فعال في الفوج.'
            );
            return;
        }

        $session->loadMissing('lesson.module.course');
        $course = $session->lesson?->module?->course;
        if ($course) {
            $isEnrolled = Enrollment::where('user_id', $user->id)
                ->where('course_id', $course->id)
                ->where('status', Enrollment::STATUS_ACTIVE)
                ->exists();
            abort_unless($isEnrolled, 403, 'Enrollment required for this session.');
        }
    }

    /**
     * Retrieve messages for a given session.
     */
    public function getMessages(string $sessionId): JsonResponse
    {
        $session = ClassroomSession::where('session_id', $sessionId)->first();

        if (!$session) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found.',
            ], 404);
        }

        $this->authorizeSessionParticipant($session);

        // Latest 100 messages (long 4-5h sessions exceed 100), returned in chronological order.
        $messages = ClassroomMessage::with('user:id,name,role,teacher_id')
            ->where('session_id', $sessionId)
            ->orderByDesc('created_at')
            ->orderByDesc('id')
            ->limit(100)
            ->get()
            ->reverse()
            ->values()
            ->map(function ($msg) {
                return [
                    'id' => $msg->id,
                    'session_id' => $msg->session_id,
                    'user_id' => $msg->user_id,
                    'sender_name' => $msg->user->name ?? 'Participant',
                    'sender_role' => $msg->user->role ?? 'student',
                    'message' => $msg->message,
                    'is_pinned' => $msg->is_pinned,
                    'created_at' => $msg->created_at->toIso8601String(),
                ];
            });

        return response()->json([
            'status' => 'success',
            'session_id' => $sessionId,
            'count' => $messages->count(),
            'messages' => $messages,
        ]);
    }

    /**
     * Store a message in the session.
     */
    public function sendMessage(Request $request, string $sessionId): JsonResponse
    {
        $validated = $request->validate([
            'message' => ['required', 'string', 'max:2000'],
            'is_pinned' => ['nullable', 'boolean'],
        ]);

        $session = ClassroomSession::where('session_id', $sessionId)->first();

        if (!$session) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found.',
            ], 404);
        }

        $this->authorizeSessionParticipant($session);

        if ($session->isEnded()) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cannot post messages to an ended classroom session.',
            ], 403);
        }

        $user = Auth::user();
        $isHostOrAdmin = ($user->id === $session->user_id || $user->hasRole(\App\Models\Role::ADMIN));
        $isPinned = $isHostOrAdmin ? ($validated['is_pinned'] ?? false) : false;

        $message = ClassroomMessage::create([
            'session_id' => $session->session_id,
            'user_id' => $user->id,
            'message' => $validated['message'],
            'is_pinned' => $isPinned,
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'Message broadcast successfully.',
            'data' => [
                'id' => $message->id,
                'session_id' => $message->session_id,
                'user_id' => $user->id,
                'sender_name' => $user->name,
                'sender_role' => $user->role,
                'message' => $message->message,
                'is_pinned' => $message->is_pinned,
                'created_at' => $message->created_at->toIso8601String(),
            ],
        ], 201);
    }

    /**
     * Record attendee entry into the live classroom.
     */
    public function recordJoin(string $sessionId): JsonResponse
    {
        $session = ClassroomSession::where('session_id', $sessionId)->first();

        if (!$session) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found.',
            ], 404);
        }

        $this->authorizeSessionParticipant($session);

        $user = Auth::user();
        $alreadyAttendedSession = ClassroomAttendance::where('session_id', $session->session_id)
            ->where('user_id', $user->id)
            ->exists();

        $attendance = ClassroomAttendance::create([
            'session_id' => $session->session_id,
            'user_id' => $user->id,
            'role' => $user->role ?? 'student',
            'joined_at' => now(),
        ]);

        if (! $alreadyAttendedSession
            && $session->cohort_id
            && ($user->role ?? 'student') === 'student'
            && ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR) === ClassroomSession::CATEGORY_REGULAR
        ) {
            $member = CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $user->id)
                ->where('status', 'active')
                ->first();

            if ($member) {
                $newAttended = (int) ($member->sessions_attended ?? 0) + 1;
                $member->update(['sessions_attended' => $newAttended]);

                if (($member->sessions_quota ?? 8) > 0 && $newAttended >= $member->sessions_quota) {
                    AppNotification::create([
                        'user_id' => $user->id,
                        'type' => 'subscription_quota_reached',
                        'title' => 'وصلت إلى الحصة الأخيرة في اشتراكك',
                        'body' => "هذه هي الحصة الأخيرة ({$newAttended}/{$member->sessions_quota}) ضمن دورتك الحالية. يرجى تجديد اشتراكك قبل الحصة القادمة.",
                        'data' => [
                            'cohort_id' => $session->cohort_id,
                            'sessions_attended' => $newAttended,
                            'sessions_quota' => $member->sessions_quota,
                        ],
                    ]);
                }
            }
        }

        $activeAttendeesCount = ClassroomAttendance::where('session_id', $session->session_id)
            ->whereNull('left_at')
            ->count();

        return response()->json([
            'status' => 'success',
            'message' => 'Attendance entry recorded.',
            'attendance_id' => $attendance->id,
            'active_attendees' => $activeAttendeesCount,
        ]);
    }

    /**
     * Record attendee exit from the live classroom.
     */
    public function recordLeave(string $sessionId): JsonResponse
    {
        $session = ClassroomSession::where('session_id', $sessionId)->first();

        if (!$session) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found.',
            ], 404);
        }

        $this->authorizeSessionParticipant($session);

        $user = Auth::user();

        $attendance = ClassroomAttendance::where('session_id', $session->session_id)
            ->where('user_id', $user->id)
            ->whereNull('left_at')
            ->latest()
            ->first();

        if ($attendance) {
            $duration = now()->diffInSeconds($attendance->joined_at);
            $attendance->update([
                'left_at' => now(),
                'duration_seconds' => $duration,
            ]);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'Attendance departure recorded.',
        ]);
    }
}
