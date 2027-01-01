<?php

namespace App\Http\Controllers\Api\Student;

use App\Http\Controllers\Controller;
use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\CohortAttendanceRecord;
use App\Models\CohortMaterial;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Support\FileDelivery;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

class CohortLibraryController extends Controller
{
    public static function buildSignedRecordingUrl(SessionRecording $recording, int $userId, int $hours = 2): string
    {
        if ($recording->isExternalUrl()) {
            return $recording->video_storage_path;
        }

        $expires = now()->addHours($hours)->timestamp;
        $sig = hash_hmac(
            'sha256',
            "{$recording->recording_code}:{$userId}:{$expires}",
            config('app.key')
        );

        return url("/api/v1/media/recordings/{$recording->recording_code}/stream?uid={$userId}&expires={$expires}&sig={$sig}");
    }

    public static function buildSignedMaterialUrl(CohortMaterial $material, int $userId, int $hours = 2): string
    {
        if ($material->file_path && (str_starts_with($material->file_path, 'http://') || str_starts_with($material->file_path, 'https://'))) {
            return $material->file_path;
        }

        $expires = now()->addHours($hours)->timestamp;
        $sig = hash_hmac(
            'sha256',
            "mat:{$material->material_code}:{$userId}:{$expires}",
            config('app.key')
        );

        return url("/api/v1/media/materials/{$material->material_code}/view?uid={$userId}&expires={$expires}&sig={$sig}");
    }

    protected function resolveLibraryAccess(?int $cohortId, int $userId): array
    {
        if (! $cohortId) {
            return ['member' => null, 'has_access' => false, 'reason' => 'not_subscribed'];
        }

        $member = CohortMember::where('cohort_id', $cohortId)
            ->where('student_id', $userId)
            ->where('status', 'active')
            ->first();

        if (! $member) {
            return ['member' => null, 'has_access' => false, 'reason' => 'not_subscribed'];
        }

        if ($member->ends_at && $member->ends_at->isPast()) {
            return ['member' => $member, 'has_access' => false, 'reason' => 'expired'];
        }

        if (! $member->hasLibraryNow()) {
            return ['member' => $member, 'has_access' => false, 'reason' => 'no_library_package'];
        }

        return ['member' => $member, 'has_access' => true, 'reason' => 'ok'];
    }

    /**
     * View cohort educational library (recordings, summaries, exercises).
     */
    public function index(Request $request, int $cohortId): JsonResponse
    {
        $student = $request->user();
        $cohort = StudyCohort::with('teacher:id,name,teacher_id,is_verified,verification_status')
            ->where('id', $cohortId)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Study cohort not found.',
            ], 404);
        }

        $access = $this->resolveLibraryAccess($cohort->id, $student->id);
        $isSubscribed = $access['has_access'];

        $member = $access['member'];
        $recordings = SessionRecording::where('cohort_id', $cohort->id)
            ->published()
            ->with('session:id,scheduled_at')
            ->orderByDesc('created_at')
            ->get()
            // A subscriber's library starts on the day their library access began.
            ->filter(fn (SessionRecording $rec) => ! $isSubscribed || $member->canWatchRecording($rec))
            ->values()
            ->map(function (SessionRecording $rec) use ($isSubscribed) {
                return [
                    'id' => $rec->id,
                    'recording_code' => $rec->recording_code,
                    'title' => $rec->title,
                    'description' => $rec->description,
                    'duration_seconds' => $rec->duration_seconds,
                    'views_count' => $rec->views_count,
                    'created_at' => $rec->created_at?->toIso8601String(),
                    'is_accessible' => $isSubscribed,
                ];
            });

        $materials = CohortMaterial::where('cohort_id', $cohort->id)
            ->published()
            ->orderByDesc('created_at')
            ->get()
            ->map(function (CohortMaterial $mat) use ($isSubscribed) {
                return [
                    'id' => $mat->id,
                    'material_code' => $mat->material_code,
                    'title' => $mat->title,
                    'description' => $mat->description,
                    'file_type' => $mat->file_type,
                    'file_size_bytes' => $mat->file_size_bytes,
                    'downloads_count' => $mat->downloads_count,
                    'created_at' => $mat->created_at?->toIso8601String(),
                    'is_accessible' => $isSubscribed,
                ];
            });

        return response()->json([
            'status' => 'success',
            'cohort' => [
                'id' => $cohort->id,
                'name' => $cohort->name,
                'subject' => $cohort->subject,
                'academic_level' => $cohort->academic_level,
                'stream' => $cohort->stream,
                'teacher' => $cohort->teacher,
            ],
            'is_subscribed' => $isSubscribed,
            'requires_subscription' => ! $isSubscribed,
            'access_reason' => $access['reason'],
            'recordings_count' => $recordings->count(),
            'materials_count' => $materials->count(),
            'recordings' => $recordings,
            'materials' => $materials,
        ]);
    }

    /**
     * Real cohort session history, attendance status, and linked recording IDs for the student.
     */
    public function sessions(Request $request, int $cohortId): JsonResponse
    {
        $student = $request->user();
        $cohort = StudyCohort::with('teacher:id,name')->find($cohortId);

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Study cohort not found.',
            ], 404);
        }

        $access = $this->resolveLibraryAccess($cohort->id, $student->id);
        $hasLibrary = $access['has_access'];

        $sessions = ClassroomSession::where('cohort_id', $cohort->id)
            ->where('status', '!=', ClassroomSession::STATUS_CANCELLED)
            ->orderBy('scheduled_at', 'desc')
            ->get();

        $sessionIds = $sessions->pluck('id')->all();
        $member = $access['member'];
        $recordingsBySession = SessionRecording::where('cohort_id', $cohort->id)
            ->published()
            ->with('session:id,scheduled_at')
            ->get()
            ->filter(fn (SessionRecording $rec) => ! $hasLibrary || $member->canWatchRecording($rec))
            ->keyBy('classroom_session_id');

        // The teacher's roll call comes first; without one, entering the live class is being present.
        $rollCall = CohortAttendanceRecord::where('student_id', $student->id)
            ->join('cohort_attendance_sessions', 'cohort_attendance_sessions.id', '=', 'cohort_attendance_records.attendance_session_id')
            ->whereIn('cohort_attendance_sessions.classroom_session_id', $sessionIds)
            ->pluck('cohort_attendance_records.status', 'cohort_attendance_sessions.classroom_session_id');
        $entered = ClassroomAttendance::where('user_id', $student->id)
            ->whereIn('session_id', $sessions->pluck('session_id'))
            ->pluck('session_id')
            ->flip();
        $missed = DB::table('session_quota_uses')->where('student_id', $student->id)->where('absent', true)
            ->whereIn('classroom_session_id', $sessionIds)
            ->pluck('classroom_session_id')
            ->flip();

        $now = now();
        $items = $sessions->map(function (ClassroomSession $session, int $idx) use ($recordingsBySession, $rollCall, $entered, $missed, $hasLibrary, $now) {
            $rec = $recordingsBySession->get($session->id);
            $at = ($session->scheduled_at ?? $session->created_at)?->copy()->timezone(config('notifications.display_timezone', 'Africa/Algiers'));
            $isLive = $session->isEffectivelyLive($now);
            $isPast = $session->status === ClassroomSession::STATUS_ENDED
                || ($session->scheduled_at && $session->scheduled_at->isPast() && ! $isLive);

            $attStatus = match ($rollCall->get($session->id)) {
                'P' => 'حاضر',
                'L' => 'متأخر',
                'A' => 'غائب',
                'E' => 'مبرر',
                default => match (true) {
                    // The teacher did not teach it, so it is not taken from anyone's balance.
                    $session->wasMissedByTeacher() => 'لم تُعقد',
                    $entered->has($session->session_id) => 'حاضر',
                    $missed->has($session->id) => 'غائب',
                    $isLive => 'مباشر الآن 🔴',
                    default => $isPast ? 'منتهية' : 'قادمة ⏳',
                },
            };

            return [
                'id' => $session->id,
                'session_id' => $session->session_id,
                'session_number' => $session->session_number ?? ($idx + 1),
                'title' => $session->title,
                'date' => $at?->format('Y-m-d'),
                'time' => $at?->format('H:i') ?? '',
                'duration_minutes' => $session->getDurationMinutes(),
                'status' => $attStatus,
                'is_live' => $isLive,
                'is_past' => $isPast,
                'recording_id' => ($rec && $hasLibrary) ? $rec->id : null,
                'has_recording' => $rec !== null,
            ];
        })->values();

        return response()->json([
            'status' => 'success',
            'cohort_id' => $cohort->id,
            'has_library_access' => $hasLibrary,
            'sessions' => $items,
        ]);
    }

    /**
     * Request secure signed streaming URL for a recorded lecture.
     */
    public function streamRecording(Request $request, int $recordingId): JsonResponse
    {
        $student = $request->user();
        $recording = SessionRecording::with('cohort')->where('id', $recordingId)->first();

        if (! $recording) {
            return response()->json([
                'status' => 'error',
                'message' => 'Recording not found.',
            ], 404);
        }

        $isOwnerOrAdmin = $recording->teacher_id === $student->id || $student->hasRole(Role::ADMIN);

        if (! $isOwnerOrAdmin) {
            $access = $this->resolveLibraryAccess($recording->cohort_id, $student->id);
            if (! $access['has_access']) {
                $message = $access['reason'] === 'no_library_package'
                    ? 'باقتك الحالية تشمل الحصص المباشرة فقط ولا تتضمن مكتبة التسجيلات. يرجى ترقية اشتراكك لفتح المكتبة.'
                    : ($access['reason'] === 'expired'
                        ? 'انتهت مدة اشتراكك في المكتبة. يرجى التجديد لمواصلة المشاهدة.'
                        : 'Active cohort subscription required to access this recorded lecture.');

                return response()->json([
                    'status' => 'error',
                    'message' => $message,
                    'requires_subscription' => true,
                    'requires_library_upgrade' => $access['reason'] === 'no_library_package',
                    'cohort_id' => $recording->cohort_id,
                ], 403);
            }

            if (! $access['member']->canWatchRecording($recording)) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'هذا التسجيل سابق لتاريخ اشتراكك في المكتبة. تظهر لك تسجيلات الحصص من يوم اشتراكك فما بعد.',
                    'reason' => 'before_library_access',
                    'cohort_id' => $recording->cohort_id,
                ], 403);
            }
        }

        $recording->increment('views_count');

        $watermarkText = "{$student->name} • " . ($student->student_id ?: $student->email);

        $signedStreamUrl = self::buildSignedRecordingUrl($recording, $student->id, 2);

        return response()->json([
            'status' => 'success',
            'recording' => [
                'id' => $recording->id,
                'recording_code' => $recording->recording_code,
                'title' => $recording->title,
                'description' => $recording->description,
                'duration_seconds' => $recording->duration_seconds,
            ],
            'stream_url' => $signedStreamUrl,
            'expires_at' => now()->addHours(2)->toIso8601String(),
            'watermark' => [
                'watermark_text' => $watermarkText,
                'student_name' => $student->name,
                'student_id' => $student->id,
            ],
        ]);
    }

    /**
     * Request access for protected educational material (PDF, Summary, Exercise).
     */
    public function downloadMaterial(Request $request, int $materialId): JsonResponse
    {
        $student = $request->user();
        $material = CohortMaterial::where('id', $materialId)->first();

        if (! $material) {
            return response()->json([
                'status' => 'error',
                'message' => 'Educational material not found.',
            ], 404);
        }

        $isOwnerOrAdmin = $material->teacher_id === $student->id || $student->hasRole(Role::ADMIN);
        if (! $isOwnerOrAdmin) {
            $access = $this->resolveLibraryAccess($material->cohort_id, $student->id);
            if (! $access['has_access']) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'Active cohort library subscription required to access this educational material.',
                    'requires_subscription' => true,
                    'cohort_id' => $material->cohort_id,
                ], 403);
            }
        }

        $material->increment('downloads_count');

        $signedUrl = self::buildSignedMaterialUrl($material, $student->id, 2);

        return response()->json([
            'status' => 'success',
            'material' => [
                'id' => $material->id,
                'material_code' => $material->material_code,
                'title' => $material->title,
                'file_type' => $material->file_type,
                'file_size_bytes' => $material->file_size_bytes,
            ],
            'download_url' => $signedUrl,
            'expires_at' => now()->addHours(2)->toIso8601String(),
        ]);
    }

    /**
     * Serve actual recorded video file with HMAC signature + live membership check + HTTP 206 Byte-Range streaming.
     */
    public function serveSignedStream(Request $request, string $recordingCode): Response
    {
        $uid = (int) $request->query('uid', 0);
        $expires = (int) $request->query('expires', 0);
        $sig = (string) $request->query('sig', '');

        if ($uid <= 0 || $expires < now()->timestamp || $sig === '') {
            abort(403, 'رابط البث منتهي الصلاحية أو غير صالح.');
        }

        $expectedSig = hash_hmac('sha256', "{$recordingCode}:{$uid}:{$expires}", config('app.key'));
        if (! hash_equals($expectedSig, $sig)) {
            abort(403, 'توقيع الحماية غير مطابق.');
        }

        $recording = SessionRecording::where('recording_code', $recordingCode)->firstOrFail();

        // Enforce active subscription or teacher ownership on every playback segment request
        if ($recording->teacher_id !== $uid) {
            $viewer = User::find($uid);
            $isAdmin = $viewer && $viewer->hasRole(Role::ADMIN);
            if (! $isAdmin) {
                $access = $this->resolveLibraryAccess($recording->cohort_id, $uid);
                if (! $access['has_access']) {
                    abort(403, 'تم إلغاء أو انتهاء صلاحية اشتراكك في المكتبة.');
                }
                if (! $access['member']->canWatchRecording($recording)) {
                    abort(403, 'هذا التسجيل سابق لتاريخ اشتراكك في المكتبة.');
                }
            }
        }

        $disk = $recording->storage_disk ?: 'public';

        if ($recording->isExternalUrl()) {
            return redirect()->away($recording->video_storage_path);
        }

        if (! Storage::disk($disk)->exists($recording->video_storage_path)) {
            abort(404, 'ملف الفيديو المسجل غير موجود في وحدة التخزين.');
        }

        // Prevent PHP execution timeouts when streaming multi-GB 4-5 hour recordings
        if (function_exists('set_time_limit')) {
            @set_time_limit(0);
        }

        // Object Storage (S3 / Cloudflare R2 / Spaces) for >100GB libraries: delegate via short-lived pre-signed URL
        if ($disk === 's3' && method_exists(Storage::disk($disk), 'temporaryUrl')) {
            try {
                return redirect()->away(
                    Storage::disk($disk)->temporaryUrl($recording->video_storage_path, now()->addHours(3))
                );
            } catch (\Throwable) {
                // Fall back to stream relay below
            }
        }

        $isLocalDriver = config("filesystems.disks.{$disk}.driver") === 'local';
        if (! $isLocalDriver) {
            $mimeType = $recording->mime_type ?: 'video/webm';
            return response()->stream(function () use ($disk, $recording) {
                $stream = Storage::disk($disk)->readStream($recording->video_storage_path);
                if (! $stream) {
                    return;
                }
                while (! feof($stream)) {
                    echo fread($stream, 1024 * 256);
                    if (ob_get_level() > 0) {
                        ob_flush();
                    }
                    flush();
                }
                fclose($stream);
            }, 200, [
                'Content-Type' => $mimeType,
                'Content-Disposition' => 'inline; filename="protected_stream"',
                'Cache-Control' => 'private, no-store, no-cache, must-revalidate, max-age=0',
            ]);
        }

        return FileDelivery::send($request, Storage::disk($disk)->path($recording->video_storage_path), [
            'Content-Type' => $recording->mime_type ?: 'video/webm',
            'Content-Disposition' => 'inline; filename="protected_stream"',
            'Cache-Control' => 'private, no-store, no-cache, must-revalidate, max-age=0',
            'Pragma' => 'no-cache',
            'Referrer-Policy' => 'no-referrer',
            'Cross-Origin-Resource-Policy' => 'same-origin',
            'X-Content-Type-Options' => 'nosniff',
        ]);
    }

    /**
     * Serve protected educational material inline with HMAC signature verification.
     */
    public function serveSignedMaterial(Request $request, string $materialCode): Response
    {
        $uid = (int) $request->query('uid', 0);
        $expires = (int) $request->query('expires', 0);
        $sig = (string) $request->query('sig', '');

        if ($uid <= 0 || $expires < now()->timestamp || $sig === '') {
            abort(403, 'رابط الملف منتهي الصلاحية أو غير صالح.');
        }

        $expectedSig = hash_hmac('sha256', "mat:{$materialCode}:{$uid}:{$expires}", config('app.key'));
        if (! hash_equals($expectedSig, $sig)) {
            abort(403, 'توقيع الحماية غير مطابق.');
        }

        $material = CohortMaterial::where('material_code', $materialCode)->firstOrFail();

        if ($material->teacher_id !== $uid) {
            $viewer = User::find($uid);
            $isAdmin = $viewer && $viewer->hasRole(Role::ADMIN);
            if (! $isAdmin) {
                $access = $this->resolveLibraryAccess($material->cohort_id, $uid);
                if (! $access['has_access']) {
                    abort(403, 'الاشتراك في المكتبة مطلوب لعرض هذا الملف.');
                }
            }
        }

        if ($material->file_path && (str_starts_with($material->file_path, 'http://') || str_starts_with($material->file_path, 'https://'))) {
            return redirect()->away($material->file_path);
        }

        if (! Storage::disk('public')->exists($material->file_path)) {
            abort(404, 'الملف غير موجود في وحدة التخزين.');
        }

        return FileDelivery::send($request, Storage::disk('public')->path($material->file_path), [
            'Content-Type' => Storage::disk('public')->mimeType($material->file_path) ?: 'application/octet-stream',
            'Content-Disposition' => 'inline; filename="' . basename($material->file_path) . '"',
            'Cache-Control' => 'private, no-store, max-age=0',
            'X-Content-Type-Options' => 'nosniff',
            'Referrer-Policy' => 'no-referrer',
        ]);
    }
}
