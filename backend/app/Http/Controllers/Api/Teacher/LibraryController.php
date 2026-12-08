<?php

namespace App\Http\Controllers\Api\Teacher;

use App\Http\Controllers\Api\Student\CohortLibraryController;
use App\Http\Controllers\Controller;
use App\Jobs\ProcessVideoRecordingJob;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMaterial;
use App\Models\CohortMember;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\CacheManagerService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

class LibraryController extends Controller
{
    public const CHUNK_SIZE_BYTES = 8388608; // 8 MB chunks -> up to 40+ GB single files cleanly

    /** Largest single chunk the chunk endpoint accepts (its file rule is max:65536 KB). */
    public const MAX_CHUNK_SIZE_BYTES = 67108864;

    /**
     * Resolve configured persistent disk for large >100GB educational libraries (S3/R2 or Railway Volume).
     */
    protected function resolveRecordingsDisk(): string
    {
        $preferred = (string) config('filesystems.recordings_disk', config('filesystems.default', 'public'));
        if ($preferred === 's3') {
            $bucket = (string) config('filesystems.disks.s3.bucket', '');
            $key = (string) config('filesystems.disks.s3.key', '');
            if ($bucket !== '' && $key !== '') {
                return 's3';
            }
        }

        return 'public';
    }

    /**
     * Resolve or create the ClassroomSession bound to a recording upload (marks manual LIB_* uploads ended).
     */
    protected function resolveOrCreateRecordingSession(User $teacher, string $sessionId, ?int $cohortId, string $title): ClassroomSession
    {
        $session = ClassroomSession::where('session_id', $sessionId)
            ->where('user_id', $teacher->id)
            ->first();

        if ($session) {
            return $session;
        }

        $isManualLibraryUpload = str_starts_with($sessionId, 'LIB_');

        return ClassroomSession::create([
            'session_id' => $sessionId,
            'user_id' => $teacher->id,
            'cohort_id' => $cohortId,
            'title' => $title,
            'status' => $isManualLibraryUpload ? ClassroomSession::STATUS_ENDED : ClassroomSession::STATUS_ACTIVE,
            'started_at' => now(),
            'ended_at' => $isManualLibraryUpload ? now() : null,
        ]);
    }

    /**
     * Shared extension normalizer across single-shot & multi-GB chunked uploads.
     */
    protected function resolveVideoExtension(?string $filename, ?string $mimeType): string
    {
        $ext = strtolower(pathinfo((string) $filename, PATHINFO_EXTENSION));
        $mime = strtolower((string) $mimeType);
        if (! in_array($ext, ['webm', 'mp4', 'mov', 'mkv', 'm4v', 'ogg'], true)) {
            $ext = str_contains($mime, 'mp4') ? 'mp4' : 'webm';
        }

        return $ext;
    }

    /**
     * Persist recording DB record, clear teacher & student caches, notify library subscribers, and queue post-processing.
     */
    protected function finalizeUploadedRecording(
        User $teacher,
        ClassroomSession $session,
        ?int $cohortId,
        array $meta,
        string $recordingCode,
        string $storedPath,
        string $disk,
        int $fileSizeBytes,
        string $mimeType,
        CacheManagerService $cache
    ): SessionRecording {
        $recording = SessionRecording::create([
            'recording_code' => $recordingCode,
            'classroom_session_id' => $session->id,
            'cohort_id' => $cohortId,
            'teacher_id' => $teacher->id,
            'title' => $meta['title'],
            'description' => $meta['description'] ?? null,
            'video_storage_path' => $storedPath,
            'storage_disk' => $disk,
            'save_mode' => $meta['save_mode'] ?? 'live_capture',
            'mime_type' => $mimeType,
            'processing_status' => 'ready',
            'duration_seconds' => (int) ($meta['duration_seconds'] ?? 0),
            'file_size_bytes' => $fileSizeBytes,
            'is_published' => (bool) ($meta['is_published'] ?? true),
        ]);

        $cache->invalidateTeacher($teacher->id);
        $this->notifyEnrolledLibraryStudents($recording, $cache);
        ProcessVideoRecordingJob::dispatch($recording->id);

        return $recording;
    }
    /**
     * List all recordings (and summary materials) across the teacher's cohorts and live sessions.
     */
    public function allTeacherRecordings(Request $request): JsonResponse
    {
        $teacher = $request->user();
        $cohortFilter = $request->query('cohort_id');

        $recordingsQuery = SessionRecording::where('teacher_id', $teacher->id)
            ->with(['cohort:id,name,subject', 'session:id,session_id,title,scheduled_at'])
            ->orderByDesc('created_at');

        if ($cohortFilter !== null && $cohortFilter !== '') {
            $recordingsQuery->where('cohort_id', (int) $cohortFilter);
        }

        $recordings = $recordingsQuery->get()
            ->map(function (SessionRecording $rec) use ($teacher) {
                return [
                    'id' => $rec->id,
                    'recording_code' => $rec->recording_code,
                    'title' => $rec->title,
                    'description' => $rec->description,
                    'cohort_id' => $rec->cohort_id,
                    'cohort_name' => $rec->cohort?->name ?? 'جلسة مستقلة',
                    'subject' => $rec->cohort?->subject ?? 'مادة تعليمية',
                    'session_id' => $rec->session?->session_id,
                    'storage_disk' => $rec->storage_disk ?? 'public',
                    'save_mode' => $rec->save_mode ?? 'cloud_library',
                    'mime_type' => $rec->mime_type ?? 'video/webm',
                    'processing_status' => $rec->processing_status ?? 'ready',
                    'duration_seconds' => $rec->duration_seconds,
                    'file_size_bytes' => $rec->file_size_bytes,
                    'is_published' => (bool) $rec->is_published,
                    'views_count' => $rec->views_count,
                    'stream_url' => CohortLibraryController::buildSignedRecordingUrl($rec, $teacher->id),
                    'created_at' => $rec->created_at?->toIso8601String(),
                ];
            });

        $materialsQuery = CohortMaterial::where('teacher_id', $teacher->id)
            ->with('cohort:id,name,subject')
            ->orderByDesc('created_at');

        if ($cohortFilter !== null && $cohortFilter !== '') {
            $materialsQuery->where('cohort_id', (int) $cohortFilter);
        }

        $materials = $materialsQuery->get()
            ->map(function (CohortMaterial $mat) {
                return [
                    'id' => $mat->id,
                    'material_code' => $mat->material_code,
                    'title' => $mat->title,
                    'description' => $mat->description,
                    'cohort_id' => $mat->cohort_id,
                    'cohort_name' => $mat->cohort?->name ?? 'فوج دراسي',
                    'subject' => $mat->cohort?->subject ?? 'مادة تعليمية',
                    'file_type' => $mat->file_type,
                    'file_size_bytes' => $mat->file_size_bytes,
                    'is_published' => (bool) $mat->is_published,
                    'downloads_count' => $mat->downloads_count,
                    'created_at' => $mat->created_at?->toIso8601String(),
                ];
            });

        $totalLibraryBytes = (int) SessionRecording::where('teacher_id', $teacher->id)->sum('file_size_bytes')
            + (int) CohortMaterial::where('teacher_id', $teacher->id)->sum('file_size_bytes');

        return response()->json([
            'status' => 'success',
            'recordings' => $recordings,
            'materials' => $materials,
            'storage_info' => [
                'disk' => $this->resolveRecordingsDisk(),
                'root_path' => config('filesystems.disks.public.root'),
                'volume_persistent' => ! empty(env('RAILWAY_VOLUME_MOUNT_PATH')) || $this->resolveRecordingsDisk() === 's3',
                'total_size_bytes' => $totalLibraryBytes,
                'total_size_gb' => round($totalLibraryBytes / (1024 * 1024 * 1024), 2),
                'supports_resumable_chunks' => true,
                'chunk_size_bytes' => self::CHUNK_SIZE_BYTES,
            ],
        ]);
    }

    /**
     * Initialize a resumable chunked multi-GB recording upload (for 4-5 hour HD/4K live sessions).
     */
    public function initChunkedUpload(Request $request): JsonResponse
    {
        $teacher = $request->user();
        $validated = $request->validate([
            'session_id' => 'nullable|string|max:120',
            'cohort_id' => 'nullable|integer|exists:study_cohorts,id',
            'title' => 'required|string|max:200',
            'description' => 'nullable|string|max:2000',
            'filename' => 'required|string|max:255',
            'mime_type' => 'nullable|string|max:120',
            'total_size_bytes' => 'required|integer|min:1',
            'total_chunks' => 'required|integer|min:1|max:5000',
            'chunk_size_bytes' => 'nullable|integer|min:1|max:' . self::MAX_CHUNK_SIZE_BYTES,
            'duration_seconds' => 'nullable|integer|min:0',
            'save_mode' => 'nullable|string|in:cloud_library,live_capture,uploaded_file,external_link',
            'is_published' => 'nullable|boolean',
        ]);

        if (! empty($validated['cohort_id'])) {
            StudyCohort::where('id', $validated['cohort_id'])
                ->where('teacher_id', $teacher->id)
                ->firstOrFail();
        }

        // The chunk size and count must agree with what the app will actually send, otherwise
        // "complete" waits for parts that never come. A client that names its chunk size gets
        // it; an older client only sends its count, so pick the size that yields exactly that count.
        $totalBytes = (int) $validated['total_size_bytes'];
        if (! empty($validated['chunk_size_bytes'])) {
            $chunkSize = (int) $validated['chunk_size_bytes'];
            $totalChunks = (int) ceil($totalBytes / $chunkSize);
            if ($totalChunks > 5000) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'حجم الجزء صغير جداً بالنسبة لحجم الفيديو.',
                ], 422);
            }
        } else {
            $totalChunks = (int) $validated['total_chunks'];
            $chunkSize = (int) ceil($totalBytes / $totalChunks);
            if ($chunkSize > self::MAX_CHUNK_SIZE_BYTES) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'عدد الأجزاء قليل جداً بالنسبة لحجم الفيديو.',
                ], 422);
            }
        }

        $uploadId = 'UPL_' . strtoupper(Str::random(16));
        $dir = "chunked_uploads/{$teacher->id}_{$uploadId}";

        $manifest = [
            'upload_id' => $uploadId,
            'teacher_id' => $teacher->id,
            'session_id' => $validated['session_id'] ?: ('LIB_' . ($validated['cohort_id'] ?? 0) . '_' . time()),
            'cohort_id' => $validated['cohort_id'] ?? null,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'filename' => $validated['filename'],
            'mime_type' => $validated['mime_type'] ?? 'video/mp4',
            'total_size_bytes' => $totalBytes,
            'total_chunks' => $totalChunks,
            'chunk_size_bytes' => $chunkSize,
            'duration_seconds' => (int) ($validated['duration_seconds'] ?? 0),
            'save_mode' => $validated['save_mode'] ?? 'live_capture',
            'is_published' => array_key_exists('is_published', $validated) ? (bool) $validated['is_published'] : true,
            'created_at' => now()->toIso8601String(),
        ];

        Storage::disk('local')->put("{$dir}/manifest.json", json_encode($manifest));

        return response()->json([
            'status' => 'success',
            'upload_id' => $uploadId,
            'chunk_size_bytes' => $chunkSize,
            'total_chunks' => $totalChunks,
            'uploaded_chunks' => [],
        ], 201);
    }

    /**
     * Receive and persist a single chunk (typically 8 MB) of a multi-GB recording upload.
     */
    public function uploadRecordingChunk(Request $request, string $uploadId): JsonResponse
    {
        if (! preg_match('/^[A-Za-z0-9_-]{8,64}$/', $uploadId)) {
            return response()->json(['status' => 'error', 'message' => 'Invalid upload ID.'], 422);
        }

        $teacher = $request->user();
        $dir = "chunked_uploads/{$teacher->id}_{$uploadId}";
        $manifestRaw = Storage::disk('local')->exists("{$dir}/manifest.json")
            ? Storage::disk('local')->get("{$dir}/manifest.json")
            : null;

        if (! $manifestRaw) {
            return response()->json(['status' => 'error', 'message' => 'Upload session not found or expired.'], 404);
        }

        $manifest = json_decode($manifestRaw, true);
        if (! is_array($manifest) || (int) ($manifest['teacher_id'] ?? 0) !== (int) $teacher->id) {
            return response()->json(['status' => 'error', 'message' => 'Unauthorized upload session.'], 403);
        }

        $validated = $request->validate([
            'chunk_index' => 'required|integer|min:0',
            'chunk_file' => 'required|file|max:65536', // up to 64 MB per chunk
        ]);

        $chunkIndex = (int) $validated['chunk_index'];
        $totalChunks = (int) ($manifest['total_chunks'] ?? 0);
        if ($chunkIndex >= $totalChunks) {
            return response()->json(['status' => 'error', 'message' => 'Chunk index out of bounds.'], 422);
        }

        $chunkFile = $request->file('chunk_file');
        Storage::disk('local')->putFileAs($dir, $chunkFile, "part_{$chunkIndex}.bin");

        return response()->json([
            'status' => 'success',
            'upload_id' => $uploadId,
            'chunk_index' => $chunkIndex,
            'received' => true,
        ]);
    }

    /**
     * Stream-assemble all received chunks sequentially (with <4MB PHP RAM) into persistent S3/Volume storage.
     */
    public function completeChunkedUpload(Request $request, string $uploadId, CacheManagerService $cache): JsonResponse
    {
        if (! preg_match('/^[A-Za-z0-9_-]{8,64}$/', $uploadId)) {
            return response()->json(['status' => 'error', 'message' => 'Invalid upload ID.'], 422);
        }

        if (function_exists('set_time_limit')) {
            @set_time_limit(0);
        }

        $teacher = $request->user();
        $dir = "chunked_uploads/{$teacher->id}_{$uploadId}";
        if (! Storage::disk('local')->exists("{$dir}/manifest.json")) {
            return response()->json(['status' => 'error', 'message' => 'Upload session not found or expired.'], 404);
        }

        $manifest = json_decode(Storage::disk('local')->get("{$dir}/manifest.json"), true);
        if (! is_array($manifest) || (int) ($manifest['teacher_id'] ?? 0) !== (int) $teacher->id) {
            return response()->json(['status' => 'error', 'message' => 'Unauthorized upload session.'], 403);
        }

        $totalChunks = (int) ($manifest['total_chunks'] ?? 0);
        $missing = [];
        for ($i = 0; $i < $totalChunks; $i++) {
            if (! Storage::disk('local')->exists("{$dir}/part_{$i}.bin")) {
                $missing[] = $i;
            }
        }

        if (! empty($missing)) {
            return response()->json([
                'status' => 'error',
                'message' => 'بعض أجزاء الفيديو لم تكتمل بعد.',
                'missing_chunks' => $missing,
            ], 422);
        }

        $receivedBytes = 0;
        for ($i = 0; $i < $totalChunks; $i++) {
            $receivedBytes += (int) Storage::disk('local')->size("{$dir}/part_{$i}.bin");
        }
        $expectedBytes = (int) ($manifest['total_size_bytes'] ?? 0);
        if ($expectedBytes > 0 && $receivedBytes !== $expectedBytes) {
            return response()->json([
                'status' => 'error',
                'message' => 'حجم الأجزاء المستلمة لا يطابق حجم الفيديو، أعد الرفع.',
                'expected_bytes' => $expectedBytes,
                'received_bytes' => $receivedBytes,
            ], 422);
        }

        $cohortId = ! empty($manifest['cohort_id']) ? (int) $manifest['cohort_id'] : null;
        if ($cohortId) {
            StudyCohort::where('id', $cohortId)
                ->where('teacher_id', $teacher->id)
                ->firstOrFail();
        }

        $session = $this->resolveOrCreateRecordingSession(
            $teacher,
            (string) $manifest['session_id'],
            $cohortId,
            (string) $manifest['title']
        );

        $recordingCode = SessionRecording::generateUniqueRecordingCode();
        $ext = $this->resolveVideoExtension($manifest['filename'] ?? '', $manifest['mime_type'] ?? '');
        $mimeType = $manifest['mime_type'] ?: ($ext === 'mp4' ? 'video/mp4' : 'video/webm');
        $targetDisk = $this->resolveRecordingsDisk();
        $folder = 'recordings/cohort_' . ($cohortId ?? 'general') . '/' . $session->session_id;
        $storedPath = "{$folder}/{$recordingCode}.{$ext}";

        $assembledTemp = tempnam(sys_get_temp_dir(), 'pindo_assembled_');
        $outHandle = fopen($assembledTemp, 'wb');
        if ($outHandle === false) {
            return response()->json(['status' => 'error', 'message' => 'Unable to open assembly buffer.'], 500);
        }

        try {
            for ($i = 0; $i < $totalChunks; $i++) {
                $inStream = Storage::disk('local')->readStream("{$dir}/part_{$i}.bin");
                if ($inStream === false) {
                    throw new \RuntimeException("Missing readable stream for chunk {$i}");
                }
                stream_copy_to_stream($inStream, $outHandle);
                fclose($inStream);
            }
            fclose($outHandle);
            $outHandle = null;

            $finalSizeBytes = (int) filesize($assembledTemp);
            $readStream = fopen($assembledTemp, 'rb');
            if ($readStream === false) {
                throw new \RuntimeException('Failed reading assembled recording stream.');
            }
            Storage::disk($targetDisk)->writeStream($storedPath, $readStream);
            if (is_resource($readStream)) {
                fclose($readStream);
            }
        } finally {
            if (is_resource($outHandle)) {
                fclose($outHandle);
            }
            if ($assembledTemp && file_exists($assembledTemp)) {
                @unlink($assembledTemp);
            }
            Storage::disk('local')->deleteDirectory($dir);
        }

        $recording = $this->finalizeUploadedRecording(
            $teacher,
            $session,
            $cohortId,
            [
                'title' => (string) $manifest['title'],
                'description' => $manifest['description'] ?? null,
                'save_mode' => $manifest['save_mode'] ?? 'live_capture',
                'duration_seconds' => (int) ($manifest['duration_seconds'] ?? 0),
                'is_published' => (bool) ($manifest['is_published'] ?? true),
            ],
            $recordingCode,
            $storedPath,
            $targetDisk,
            $finalSizeBytes,
            $mimeType,
            $cache
        );

        return response()->json([
            'status' => 'success',
            'message' => 'تم تجميع وحفظ تسجيل الحصة الكامل في المكتبة السحابية بنجاح.',
            'recording' => $recording,
            'stream_url' => CohortLibraryController::buildSignedRecordingUrl($recording, $teacher->id),
        ], 201);
    }

    /**
     * Upload a live or pre-recorded session video directly to persistent storage (Railway Volume / S3).
     */
    public function uploadSessionRecording(Request $request, string $sessionId, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();

        $validated = $request->validate([
            'video_file' => 'required|file|mimetypes:video/webm,video/mp4,video/iso.segment,video/quicktime,video/x-matroska,video/ogg,video/x-m4v,video/3gpp,video/x-flv,video/mp2t,audio/webm,audio/mp4,audio/ogg,application/mp4,application/x-matroska,application/octet-stream|max:524288',
            'title' => 'required|string|max:200',
            'description' => 'nullable|string',
            'cohort_id' => 'nullable|integer|exists:study_cohorts,id',
            'duration_seconds' => 'nullable|integer|min:0',
            'save_mode' => 'nullable|string|in:cloud_library,live_capture,uploaded_file,external_link',
            'is_published' => 'nullable|boolean',
        ]);

        $existingSession = ClassroomSession::where('session_id', $sessionId)
            ->where('user_id', $teacher->id)
            ->first();

        $cohortId = $validated['cohort_id'] ?? $existingSession?->cohort_id;
        if ($cohortId) {
            StudyCohort::where('id', $cohortId)
                ->where('teacher_id', $teacher->id)
                ->firstOrFail();
        }

        $session = $this->resolveOrCreateRecordingSession($teacher, $sessionId, $cohortId, $validated['title']);

        $file = $request->file('video_file');
        $recordingCode = SessionRecording::generateUniqueRecordingCode();
        $clientMime = strtolower((string) ($file->getClientMimeType() ?: $file->getMimeType() ?: ''));
        $ext = $this->resolveVideoExtension($file->getClientOriginalName(), $clientMime);
        $targetDisk = $this->resolveRecordingsDisk();
        $folder = 'recordings/cohort_' . ($cohortId ?? 'general') . '/' . $session->session_id;
        $storedPath = $file->storeAs($folder, "{$recordingCode}.{$ext}", $targetDisk);

        $recording = $this->finalizeUploadedRecording(
            $teacher,
            $session,
            $cohortId,
            [
                'title' => $validated['title'],
                'description' => $validated['description'] ?? null,
                'save_mode' => $validated['save_mode'] ?? 'live_capture',
                'duration_seconds' => (int) ($validated['duration_seconds'] ?? 0),
                'is_published' => $request->has('is_published') ? $request->boolean('is_published') : true,
            ],
            $recordingCode,
            $storedPath,
            $targetDisk,
            (int) $file->getSize(),
            $file->getClientMimeType() ?: ($ext === 'mp4' ? 'video/mp4' : 'video/webm'),
            $cache
        );

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفع وحفظ تسجيل البث في المكتبة السحابية بنجاح.',
            'recording' => $recording,
            'stream_url' => CohortLibraryController::buildSignedRecordingUrl($recording, $teacher->id),
        ], 201);
    }

    /**
     * Immediately clear student dashboard caches and notify library subscribers.
     */
    protected function notifyEnrolledLibraryStudents(SessionRecording $recording, CacheManagerService $cache): void
    {
        if (! $recording->is_published || ! $recording->cohort_id) {
            return;
        }

        $studentIds = CohortMember::where('cohort_id', $recording->cohort_id)
            ->where('status', 'active')
            ->where('library_access', true)
            ->pluck('student_id')
            ->unique();

        foreach ($studentIds as $studentId) {
            $cache->invalidateStudent((int) $studentId);
            AppNotification::create([
                'user_id' => $studentId,
                'type' => AppNotification::TYPE_RECORDING_READY,
                'title' => 'تسجيل حصة جديد متاح في المكتبة 🎬',
                'body' => "تمت إضافة تسجيل \"{$recording->title}\" إلى مكتبة الفوج.",
                'data' => [
                    'recording_id' => $recording->id,
                    'recording_code' => $recording->recording_code,
                    'cohort_id' => $recording->cohort_id,
                ],
            ]);
        }
    }

    /**
     * Teacher preview stream URL for own recording.
     */
    public function streamTeacherRecording(Request $request, int $id): JsonResponse
    {
        $teacher = $request->user();
        $recording = SessionRecording::where('id', $id)
            ->where('teacher_id', $teacher->id)
            ->firstOrFail();

        return response()->json([
            'status' => 'success',
            'recording' => $recording,
            'stream_url' => CohortLibraryController::buildSignedRecordingUrl($recording, $teacher->id),
            'expires_at' => now()->addHours(3)->toIso8601String(),
        ]);
    }
    /**
     * List all recordings for a specific cohort.
     */
    public function getRecordings(Request $request, int $cohortId): JsonResponse
    {
        $cohort = StudyCohort::where('id', $cohortId)
            ->where('teacher_id', $request->user()->id)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cohort not found or unauthorized.',
            ], 404);
        }

        $recordings = SessionRecording::where('cohort_id', $cohort->id)
            ->with('session:id,session_id,title,scheduled_at,started_at,ended_at')
            ->orderByDesc('created_at')
            ->get();

        return response()->json([
            'status' => 'success',
            'cohort_id' => $cohort->id,
            'recordings' => $recordings,
        ]);
    }

    /**
     * Publish or attach a session recording to a cohort.
     */
    public function publishRecording(Request $request, int $cohortId, CacheManagerService $cache): JsonResponse
    {
        $cohort = StudyCohort::where('id', $cohortId)
            ->where('teacher_id', $request->user()->id)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cohort not found or unauthorized.',
            ], 404);
        }

        $validated = $request->validate([
            'classroom_session_id' => 'required|exists:classroom_sessions,id',
            'title' => 'required|string|max:200',
            'description' => 'nullable|string',
            'video_storage_path' => 'required|string|max:500',
            'duration_seconds' => 'nullable|integer|min:0',
            'file_size_bytes' => 'nullable|integer|min:0',
            'is_published' => 'nullable|boolean',
        ]);

        $teacherId = (int) $request->user()->id;

        // The session must belong to this teacher (admins may attach to any session).
        $ownsSession = \App\Models\ClassroomSession::whereKey($validated['classroom_session_id'])
            ->where('user_id', $teacherId)
            ->exists();
        if (! $ownsSession && ! $request->user()->hasRole(\App\Models\Role::ADMIN)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found or unauthorized.',
            ], 404);
        }

        if ($error = $this->rejectForeignStoragePath($validated['video_storage_path'], $teacherId, SessionRecording::class, 'video_storage_path')) {
            return $error;
        }

        $recording = SessionRecording::create([
            'classroom_session_id' => $validated['classroom_session_id'],
            'cohort_id' => $cohort->id,
            'teacher_id' => $request->user()->id,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'video_storage_path' => $validated['video_storage_path'],
            'save_mode' => str_starts_with($validated['video_storage_path'], 'http') ? 'external_link' : 'cloud_library',
            'duration_seconds' => $validated['duration_seconds'] ?? 0,
            'file_size_bytes' => $validated['file_size_bytes'] ?? null,
            'is_published' => $validated['is_published'] ?? true,
        ]);

        $cache->invalidateTeacher((int) $request->user()->id);
        $this->notifyEnrolledLibraryStudents($recording, $cache);

        return response()->json([
            'status' => 'success',
            'message' => 'Session recording published to cohort library.',
            'recording' => $recording,
        ], 201);
    }

    /**
     * Update recording metadata, target cohort, or publish visibility.
     */
    public function updateRecording(Request $request, int $id, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $recording = SessionRecording::where('id', $id)
            ->where('teacher_id', $teacher->id)
            ->first();

        if (! $recording) {
            return response()->json([
                'status' => 'error',
                'message' => 'Recording not found or unauthorized.',
            ], 404);
        }

        $validated = $request->validate([
            'title' => 'sometimes|required|string|max:200',
            'description' => 'nullable|string|max:2000',
            'cohort_id' => 'sometimes|nullable|integer|exists:study_cohorts,id',
            'is_published' => 'sometimes|boolean',
        ]);

        $oldCohortId = $recording->cohort_id;
        $wasPublished = (bool) $recording->is_published;

        if (array_key_exists('cohort_id', $validated) && $validated['cohort_id'] !== null) {
            $cohort = StudyCohort::where('id', $validated['cohort_id'])
                ->where('teacher_id', $teacher->id)
                ->first();
            if (! $cohort) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'الفوج المحدد غير موجود أو لا يتبع حسابك.',
                ], 422);
            }
        }

        $recording->update([
            'title' => $validated['title'] ?? $recording->title,
            'description' => array_key_exists('description', $validated) ? $validated['description'] : $recording->description,
            'cohort_id' => array_key_exists('cohort_id', $validated) ? $validated['cohort_id'] : $recording->cohort_id,
            'is_published' => array_key_exists('is_published', $validated) ? (bool) $validated['is_published'] : $recording->is_published,
        ]);

        $recording->refresh()->load(['cohort:id,name,subject']);

        $cache->invalidateTeacher((int) $teacher->id);
        foreach (array_filter(array_unique([$oldCohortId, $recording->cohort_id])) as $cid) {
            $studentIds = CohortMember::where('cohort_id', $cid)
                ->where('status', 'active')
                ->pluck('student_id')
                ->unique();
            foreach ($studentIds as $studentId) {
                $cache->invalidateStudent((int) $studentId);
            }
        }

        if (! $wasPublished && $recording->is_published) {
            $this->notifyEnrolledLibraryStudents($recording, $cache);
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم تحديث بيانات التسجيل في المكتبة بنجاح.',
            'recording' => $recording,
            'stream_url' => CohortLibraryController::buildSignedRecordingUrl($recording, $teacher->id),
        ]);
    }

    /**
     * Delete a session recording.
     */
    public function deleteRecording(Request $request, int $id, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $recording = SessionRecording::where('id', $id)
            ->where('teacher_id', $teacher->id)
            ->first();

        if (! $recording) {
            return response()->json([
                'status' => 'error',
                'message' => 'Recording not found or unauthorized.',
            ], 404);
        }

        if (! $recording->isExternalUrl()) {
            $disk = $recording->storage_disk ?: 'public';
            if (Storage::disk($disk)->exists($recording->video_storage_path)) {
                Storage::disk($disk)->delete($recording->video_storage_path);
            }
        }

        $cohortId = $recording->cohort_id;
        $recording->delete();

        $cache->invalidateTeacher((int) $teacher->id);
        if ($cohortId) {
            $studentIds = CohortMember::where('cohort_id', $cohortId)
                ->where('status', 'active')
                ->pluck('student_id')
                ->unique();
            foreach ($studentIds as $studentId) {
                $cache->invalidateStudent((int) $studentId);
            }
        }

        return response()->json([
            'status' => 'success',
            'message' => 'Recording removed from library.',
        ]);
    }

    /**
     * List all educational materials for a cohort.
     */
    public function getMaterials(Request $request, int $cohortId): JsonResponse
    {
        $cohort = StudyCohort::where('id', $cohortId)
            ->where('teacher_id', $request->user()->id)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cohort not found or unauthorized.',
            ], 404);
        }

        $materials = CohortMaterial::where('cohort_id', $cohort->id)
            ->orderByDesc('created_at')
            ->get();

        return response()->json([
            'status' => 'success',
            'cohort_id' => $cohort->id,
            'materials' => $materials,
        ]);
    }

    /**
     * Upload or publish new educational material (PDF, Summary, Exercise).
     */
    public function storeMaterial(Request $request, int $cohortId): JsonResponse
    {
        $cohort = StudyCohort::where('id', $cohortId)
            ->where('teacher_id', $request->user()->id)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cohort not found or unauthorized.',
            ], 404);
        }

        $validated = $request->validate([
            'title' => 'required|string|max:200',
            'description' => 'nullable|string',
            'file_path' => 'required|string|max:500',
            'file_type' => 'nullable|string|in:pdf,summary,exercise,exam',
            'file_size_bytes' => 'nullable|integer|min:0',
            'is_published' => 'nullable|boolean',
        ]);

        if ($error = $this->rejectForeignStoragePath($validated['file_path'], (int) $request->user()->id, CohortMaterial::class, 'file_path')) {
            return $error;
        }

        $material = CohortMaterial::create([
            'cohort_id' => $cohort->id,
            'teacher_id' => $request->user()->id,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'file_path' => $validated['file_path'],
            'file_type' => $validated['file_type'] ?? 'pdf',
            'file_size_bytes' => $validated['file_size_bytes'] ?? 0,
            'is_published' => $validated['is_published'] ?? true,
        ]);

        return response()->json([
            'status' => 'success',
            'message' => 'Educational material uploaded to cohort library.',
            'material' => $material,
        ], 201);
    }

    /**
     * Upload a real PDF, Summary, or Exercise file into the cohort library.
     */
    public function uploadMaterial(Request $request, int $cohortId, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $cohort = StudyCohort::where('id', $cohortId)
            ->where('teacher_id', $teacher->id)
            ->first();

        if (! $cohort) {
            return response()->json([
                'status' => 'error',
                'message' => 'Cohort not found or unauthorized.',
            ], 404);
        }

        $validated = $request->validate([
            'file' => 'required|file|mimes:pdf,doc,docx,ppt,pptx,png,jpg,jpeg|max:51200',
            'title' => 'required|string|max:200',
            'description' => 'nullable|string',
            'file_type' => 'nullable|string|in:pdf,summary,exercise,exam',
            'is_published' => 'nullable|boolean',
        ]);

        $file = $request->file('file');
        $materialCode = CohortMaterial::generateUniqueMaterialCode();
        $ext = strtolower($file->getClientOriginalExtension() ?: 'pdf');
        $storedPath = $file->storeAs("materials/cohort_{$cohort->id}", "{$materialCode}.{$ext}", 'public');

        $material = CohortMaterial::create([
            'material_code' => $materialCode,
            'cohort_id' => $cohort->id,
            'teacher_id' => $teacher->id,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'file_path' => $storedPath,
            'file_type' => $validated['file_type'] ?? ($ext === 'pdf' ? 'pdf' : 'summary'),
            'file_size_bytes' => $file->getSize(),
            'is_published' => $request->has('is_published') ? $request->boolean('is_published') : true,
        ]);

        $studentIds = CohortMember::where('cohort_id', $cohort->id)
            ->where('status', 'active')
            ->where('library_access', true)
            ->pluck('student_id')
            ->unique();
        foreach ($studentIds as $studentId) {
            $cache->invalidateStudent((int) $studentId);
        }
        $cache->invalidateTeacher($teacher->id);

        return response()->json([
            'status' => 'success',
            'message' => 'تم رفع الملف التعليمي إلى مكتبة الفوج بنجاح.',
            'material' => $material,
        ], 201);
    }

    /**
     * Update educational material metadata or publish visibility.
     */
    public function updateMaterial(Request $request, int $id, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $material = CohortMaterial::where('id', $id)
            ->where('teacher_id', $teacher->id)
            ->first();

        if (! $material) {
            return response()->json([
                'status' => 'error',
                'message' => 'Material not found or unauthorized.',
            ], 404);
        }

        $validated = $request->validate([
            'title' => 'sometimes|required|string|max:200',
            'description' => 'nullable|string|max:2000',
            'file_type' => 'sometimes|string|in:pdf,summary,exercise,exam',
            'cohort_id' => 'sometimes|integer|exists:study_cohorts,id',
            'is_published' => 'sometimes|boolean',
        ]);

        $oldCohortId = $material->cohort_id;
        if (array_key_exists('cohort_id', $validated)) {
            $cohort = StudyCohort::where('id', $validated['cohort_id'])
                ->where('teacher_id', $teacher->id)
                ->first();
            if (! $cohort) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'الفوج المحدد غير موجود أو لا يتبع حسابك.',
                ], 422);
            }
        }

        $material->update([
            'title' => $validated['title'] ?? $material->title,
            'description' => array_key_exists('description', $validated) ? $validated['description'] : $material->description,
            'file_type' => $validated['file_type'] ?? $material->file_type,
            'cohort_id' => $validated['cohort_id'] ?? $material->cohort_id,
            'is_published' => array_key_exists('is_published', $validated) ? (bool) $validated['is_published'] : $material->is_published,
        ]);

        $cache->invalidateTeacher((int) $teacher->id);
        foreach (array_filter(array_unique([$oldCohortId, $material->cohort_id])) as $cid) {
            $studentIds = CohortMember::where('cohort_id', $cid)
                ->where('status', 'active')
                ->pluck('student_id')
                ->unique();
            foreach ($studentIds as $studentId) {
                $cache->invalidateStudent((int) $studentId);
            }
        }

        return response()->json([
            'status' => 'success',
            'message' => 'تم تحديث الملف التعليمي بنجاح.',
            'material' => $material->fresh('cohort:id,name,subject'),
        ]);
    }

    /**
     * Delete educational material.
     */
    public function deleteMaterial(Request $request, int $id, CacheManagerService $cache): JsonResponse
    {
        $material = CohortMaterial::where('id', $id)
            ->where('teacher_id', $request->user()->id)
            ->first();

        if (! $material) {
            return response()->json([
                'status' => 'error',
                'message' => 'Material not found or unauthorized.',
            ], 404);
        }

        if ($material->file_path && ! str_starts_with($material->file_path, 'http') && Storage::disk('public')->exists($material->file_path)) {
            Storage::disk('public')->delete($material->file_path);
        }

        $cohortId = $material->cohort_id;
        $material->delete();

        $cache->invalidateTeacher((int) $request->user()->id);
        if ($cohortId) {
            $studentIds = CohortMember::where('cohort_id', $cohortId)
                ->where('status', 'active')
                ->pluck('student_id')
                ->unique();
            foreach ($studentIds as $studentId) {
                $cache->invalidateStudent((int) $studentId);
            }
        }

        return response()->json([
            'status' => 'success',
            'message' => 'Material removed from library.',
        ]);
    }

    /**
     * Metadata-only publish endpoints accept a path or URL from the client. Refuse traversal,
     * absolute paths and non-https schemes, and refuse referencing a file that already belongs
     * to another teacher (which would let one teacher republish another's paid content).
     *
     * @param  class-string<\Illuminate\Database\Eloquent\Model>  $modelClass
     */
    protected function rejectForeignStoragePath(string $path, int $teacherId, string $modelClass, string $column): ?JsonResponse
    {
        $path = trim($path);
        $isUrl = (bool) preg_match('#^https?://#i', $path);

        $invalid = $path === ''
            || (! $isUrl && (str_contains($path, '..') || str_starts_with($path, '/') || str_contains($path, '\\') || str_contains($path, ':')))
            || ($isUrl && filter_var($path, FILTER_VALIDATE_URL) === false);

        if ($invalid) {
            return response()->json([
                'status' => 'error',
                'message' => 'Invalid storage path. Provide a relative library path or an https link.',
            ], 422);
        }

        if (! $isUrl) {
            $ownedByAnother = $modelClass::where($column, $path)
                ->where('teacher_id', '!=', $teacherId)
                ->exists();

            if ($ownedByAnother) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'This file belongs to another instructor and cannot be published here.',
                ], 403);
            }
        }

        return null;
    }
}
