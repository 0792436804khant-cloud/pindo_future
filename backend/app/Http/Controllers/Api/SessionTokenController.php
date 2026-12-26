<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Http\Requests\Session\GenerateTokenRequest;
use App\Models\ClassroomSession;
use App\Models\Role;
use App\Services\Cohorts\ExtraSessionService;
use App\Services\Cohorts\SessionQuotaService;
use App\Services\Streaming\LiveKitTokenService;
use App\Services\Streaming\LiveQualityService;
use App\Services\Streaming\MediaServerAllocator;
use App\Services\Streaming\ServerRecordingService;
use App\Services\Streaming\SpeakingModeService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Str;
use InvalidArgumentException;

class SessionTokenController extends Controller
{
    public function __construct(
        protected LiveKitTokenService $tokenService,
        protected LiveQualityService $quality,
        protected ServerRecordingService $serverRecording,
        protected SpeakingModeService $speaking,
        protected MediaServerAllocator $mediaServers,
        protected SessionQuotaService $quota,
        protected ExtraSessionService $extraSessions,
    ) {}

    /**
     * Generate secure LiveKit SFU access token for a classroom session.
     */
    public function generate(GenerateTokenRequest $request, string $sessionId): JsonResponse
    {
        $session = ClassroomSession::with('teacher')
            ->bySessionId($sessionId)
            ->first();

        if (! $session) {
            return response()->json([
                'status' => 'error',
                'message' => "Classroom session '{$sessionId}' was not found.",
            ], 404);
        }

        if ($session->isEnded()) {
            return response()->json([
                'status' => 'error',
                'message' => "Classroom session '{$sessionId}' has already ended.",
            ], 422);
        }

        // Normalize any prematurely activated future session back to scheduled
        $session->normalizePrematureActiveState();

        $window = $session->getBroadcastWindow();
        if ($window['state'] === 'too_early') {
            $scheduledStr = $window['scheduled_at']->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i');

            return response()->json([
                'status' => 'error',
                'window_state' => 'too_early',
                'opens_at' => $window['opens_at']->toIso8601String(),
                'scheduled_at' => $window['scheduled_at']->toIso8601String(),
                'message' => "قاعة البث مغلقة حالياً. لا يمكن الدخول إلا في الموعد المحدد للحصة ({$scheduledStr}).",
            ], 422);
        }

        if ($window['state'] === 'expired' && ! $session->isActive()) {
            return response()->json([
                'status' => 'error',
                'window_state' => 'expired',
                'message' => 'انتهت الفترة الزمنية المخصصة لهذه الحصة في البرنامج.',
            ], 422);
        }

        // Authenticated user via Sanctum (or active auth guard)
        $user = $request->user('sanctum') ?? $request->user();

        $isHost = $user && ($user->id === $session->user_id || $user->hasRole(Role::ADMIN));
        $chargeCreditForCohortSession = false;
        $usesQuota = false;

        // Phase 5 Access Gate: Check if session is tied to a Course Curriculum Lesson
        $session->loadMissing('lesson.module.course');
        $course = $session->lesson?->module?->course;

        if ($course && ! $isHost) {
            if (! $user) {
                return response()->json([
                    'status' => 'error',
                    'message' => "Enrollment required. You must sign in and enroll in '{$course->title}' to join this live classroom session.",
                    'requires_enrollment' => true,
                    'course_id' => $course->id,
                    'course_slug' => $course->slug,
                    'course_title' => $course->title,
                ], 403);
            }

            $isEnrolled = \App\Models\Enrollment::where('user_id', $user->id)
                ->where('course_id', $course->id)
                ->active()
                ->exists();

            if (! $isEnrolled) {
                return response()->json([
                    'status' => 'error',
                    'message' => "Enrollment required. You are not enrolled in '{$course->title}'. Please enroll in the course to join this live session.",
                    'requires_enrollment' => true,
                    'course_id' => $course->id,
                    'course_slug' => $course->slug,
                    'course_title' => $course->title,
                ], 403);
            }
        }

        // Phase 1 & 2 Access Gate: Check if session is tied to a Study Cohort
        if ($session->cohort_id && ! $isHost) {
            if (! $user) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'Cohort enrollment or active session credit required to join this live classroom session.',
                    'requires_enrollment' => true,
                    'cohort_id' => $session->cohort_id,
                ], 403);
            }

            $activeMember = \App\Models\CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $user->id)
                ->where('status', 'active')
                ->first();
            $isCohortMember = $activeMember !== null;

            $creditBalance = \App\Models\CreditLedger::getStudentBalance($user->id);

            // A student whose connection dropped comes back to a class they already paid for: their
            // last credit was spent on this very session, so it must not lock them out of it.
            $hasCredit = $creditBalance > 0 || \App\Models\CreditLedger::where('student_id', $user->id)
                ->where('classroom_session_id', $session->id)
                ->where('type', 'usage')
                ->exists();

            // A paid extra session opens for the student who paid for it, whatever their subscription.
            $paidExtra = $this->extraSessions->isPaidExtra($session);
            $hasPaidExtra = $paidExtra && $this->extraSessions->hasPaid($session, $user->id);

            if (! $isCohortMember && ! $hasCredit && ! $hasPaidExtra) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'Active cohort enrollment or session credit required to join this live cohort session.',
                    'requires_enrollment' => true,
                    'cohort_id' => $session->cohort_id,
                ], 403);
            }

            if ($isCohortMember) {
                if ($activeMember->hasEnded() && ! $hasCredit && ! $hasPaidExtra) {
                    return response()->json([
                        'status' => 'error',
                        'message' => 'انتهت صلاحية اشتراكك في هذا الفوج. يرجى تجديد الاشتراك للمشاركة في الحصص المباشرة.',
                        'requires_renewal' => true,
                        'cohort_id' => $session->cohort_id,
                    ], 403);
                }

                $sessionCategory = $session->session_category ?? ClassroomSession::CATEGORY_REGULAR;
                if ($sessionCategory === ClassroomSession::CATEGORY_REGULAR && ! $activeMember->live_access && ! $hasCredit) {
                    return response()->json([
                        'status' => 'error',
                        'message' => 'باقتك الحالية تشمل المكتبة الرقمية فقط ولا تتضمن البث المباشر.',
                        'requires_upgrade' => true,
                        'cohort_id' => $session->cohort_id,
                    ], 403);
                }

                if ($sessionCategory === ClassroomSession::CATEGORY_REGULAR
                    && ($activeMember->sessions_quota ?? 8) > 0
                    && ($activeMember->sessions_attended ?? 0) >= ($activeMember->sessions_quota ?? 8)
                    && ! $hasCredit
                    && ! $this->quota->hasEntered($session, $user->id)
                ) {
                    return response()->json([
                        'status' => 'error',
                        'message' => "انتهى رصيد الحصص المحددة في اشتراكك ({$activeMember->sessions_attended}/{$activeMember->sessions_quota}). يرجى تجديد الاشتراك لمتابعة الحصة القادمة.",
                        'requires_renewal' => true,
                        'sessions_attended' => $activeMember->sessions_attended,
                        'sessions_quota' => $activeMember->sessions_quota,
                        'cohort_id' => $session->cohort_id,
                    ], 403);
                }

                if ($paidExtra && ! $hasPaidExtra && ! $hasCredit) {
                    return response()->json([
                        'status' => 'error',
                        'message' => "هذه حصة إضافية مدفوعة ({$session->extra_price_dzd} دج). ادفعها وأرسل الوصل، وتدخل بعد قبوله.",
                        'requires_extra_payment' => true,
                        'extra_price_dzd' => (float) $session->extra_price_dzd,
                        'receipt_pending' => $this->extraSessions->paymentsOf($user->id, [$session->id])->isNotEmpty(),
                        'cohort_id' => $session->cohort_id,
                    ], 403);
                }
            }

            // What the subscription covers is taken from its quota; a credit pays only for a class it
            // does not cover. Both are charged after every gate passes (including "session not
            // started"), so a student who taps "join" early never pays for a class they could not enter.
            $covered = $hasPaidExtra || $isCohortMember && ! $activeMember->hasEnded() && match ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR) {
                ClassroomSession::CATEGORY_REGULAR => $activeMember->live_access
                    && (($activeMember->sessions_quota ?? 8) <= 0
                        || $activeMember->sessions_attended < ($activeMember->sessions_quota ?? 8)
                        || $this->quota->hasEntered($session, $user->id)),
                ClassroomSession::CATEGORY_EXTRA_PAID => ! $paidExtra,
                default => true,
            };
            $usesQuota = $covered && $this->quota->appliesTo($session, $user);
            $chargeCreditForCohortSession = ! $covered && $creditBalance > 0;
        }

        // If session is scheduled, only host can enter to prepare equipment
        if ($session->isScheduled() && ! $isHost) {
            return response()->json([
                'status' => 'error',
                'message' => 'The classroom session has not started yet. Please wait for the instructor.',
            ], 422);
        }

        if ($usesQuota && ! $this->quota->enter($session, $user)) {
            return response()->json([
                'status' => 'error',
                'message' => 'انتهى رصيد الحصص المحددة في اشتراكك. يرجى تجديد الاشتراك لمتابعة الحصة القادمة.',
                'requires_renewal' => true,
                'cohort_id' => $session->cohort_id,
            ], 403);
        }

        // Atomically deduct a single session credit during 18:00 join storms without double charges.
        if ($chargeCreditForCohortSession) {
            \Illuminate\Support\Facades\DB::transaction(function () use ($user, $session) {
                // The student's own row, so that two entries at the same moment cannot spend one credit twice.
                \App\Models\User::whereKey($user->id)->lockForUpdate()->first();
                $alreadyCharged = \App\Models\CreditLedger::where('student_id', $user->id)
                    ->where('classroom_session_id', $session->id)
                    ->where('type', 'usage')
                    ->exists();

                if (! $alreadyCharged) {
                    $freshBalance = \App\Models\CreditLedger::getStudentBalance($user->id);
                    if ($freshBalance > 0) {
                        \App\Models\CreditLedger::create([
                            'student_id' => $user->id,
                            'classroom_session_id' => $session->id,
                            'type' => 'usage',
                            'credits_amount' => -1,
                            'balance_after' => $freshBalance - 1,
                            'notes' => "Attended cohort session: {$session->title}",
                        ]);
                    }
                }
            });
        }

        // The first to open the class gives it a media server; everyone after gets the same one.
        $this->mediaServers->assign($session);

        if ($isHost) {
            // Publisher + Room Admin Token for Host Teacher
            $tokenData = $this->tokenService->createTeacherToken($session, $user);
        } elseif ($user && $user->hasRole(Role::STUDENT)) {
            // Subscriber + Chat Token for Enrolled Student
            $tokenData = $this->tokenService->createStudentToken($session, $user);
        } elseif ($user) {
            // Authenticated Parent or General Attendee
            $tokenData = $this->tokenService->createAttendeeToken(
                session: $session,
                identity: "user_{$user->id}",
                name: $user->name,
                role: $user->role ?? 'attendee'
            );
        } else {
            // Guest Attendee (Public via Deep Link)
            $participantName = $request->input('participant_name', 'Guest Student');
            $guestIdentity = 'guest_' . strtolower(Str::random(8));

            $tokenData = $this->tokenService->createAttendeeToken(
                session: $session,
                identity: $guestIdentity,
                name: $participantName,
                role: 'guest'
            );
        }

        $recordsOnServer = $this->serverRecording->recordsOnServer($session);

        return response()->json([
            'status' => 'success',
            'server_url' => $tokenData['server_url'],
            'token' => $tokenData['token'],
            'session' => [
                'session_id' => $session->session_id,
                'cohort_id' => $session->cohort_id,
                'title' => $session->title,
                'status' => $session->status,
                'max_participants' => $session->max_participants,
                // Device recording. Off when LiveKit records the class, so no app records it twice.
                'recording_enabled' => (bool) ($session->settings['recording_enabled'] ?? false) && ! $recordsOnServer,
                'server_recording' => $recordsOnServer,
                // Speaking mode: the teacher can open students' microphones (students still join listen-only).
                'speaking' => $this->speaking->settingsFor($session),
            ],
            'participant' => [
                'identity' => $tokenData['identity'],
                'role' => $tokenData['role'],
                'watermark_text' => $tokenData['watermark_text'] ?? null,
                'can_publish' => $tokenData['can_publish'],
                'can_subscribe' => $tokenData['can_subscribe'],
                'expires_in' => $tokenData['expires_in'],
            ],
            'telemetry' => $this->quality->clientConfig($user),
            'streaming_policy' => [
                'provider' => config('streaming.provider', 'livekit'),
                'preferred_codecs' => config('streaming.codec_priority', ['h264', 'vp8', 'vp9', 'av1', 'h265']),
                'hardware_acceleration' => true,
                'min_upload_mbps_for_4k' => (float) config('streaming.thresholds.min_upload_mbps_for_4k'),
                'min_upload_mbps_for_1080' => (float) config('streaming.thresholds.min_upload_mbps_for_1080'),
                'abr_layers' => config('streaming.abr_layers'),
                'smart_split' => config('streaming.profiles.high_hd'),
                'hls_cdn_enabled' => ! empty(config('streaming.hls_cdn.provider')),
            ],
        ]);
    }

    /**
     * Receives a payload and answers at once, so the teacher's app can time its real upload
     * before the class and start with a quality the line can sustain.
     */
    public function networkProbe(Request $request): JsonResponse
    {
        $bytesReceived = 0;
        if ($request->hasFile('probe')) {
            $bytesReceived = (int) $request->file('probe')->getSize();
        } else {
            $payload = $request->input('payload');
            $bytesReceived = is_string($payload) ? strlen($payload) : strlen((string) $request->getContent());
        }

        return response()->json([
            'status' => 'success',
            'data' => [
                'bytes_received' => $bytesReceived,
                'min_upload_mbps_for_4k' => (float) config('streaming.thresholds.min_upload_mbps_for_4k'),
                'min_upload_mbps_for_1080' => (float) config('streaming.thresholds.min_upload_mbps_for_1080'),
                'recommended_max_preset' => 'high_hd',
                'server_time_utc' => now()->toIso8601String(),
            ],
        ]);
    }

    /**
     * Verify and inspect a LiveKit SFU access token.
     */
    public function verify(Request $request, string $sessionId): JsonResponse
    {
        $token = $request->input('token');

        if (! $token) {
            return response()->json([
                'status' => 'error',
                'message' => 'Token parameter is required.',
            ], 400);
        }

        try {
            $session = ClassroomSession::bySessionId($sessionId)->first();
            $claims = ($session ? $this->tokenService->forSession($session) : $this->tokenService)->validateToken($token);

            $roomClaim = $claims['video']['room'] ?? null;
            if ($roomClaim !== $sessionId) {
                return response()->json([
                    'status' => 'error',
                    'message' => "Token was issued for room '{$roomClaim}', not '{$sessionId}'.",
                ], 422);
            }

            return response()->json([
                'status' => 'success',
                'valid' => true,
                'claims' => $claims,
            ]);
        } catch (InvalidArgumentException $e) {
            return response()->json([
                'status' => 'error',
                'valid' => false,
                'message' => $e->getMessage(),
            ], 422);
        }
    }
}
