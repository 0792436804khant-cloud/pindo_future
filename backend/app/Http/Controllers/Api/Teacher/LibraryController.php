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
use App\Services\CacheManagerService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

class LibraryController extends Controller
{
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

        return response()->json([
            'status' => 'success',
            'recordings' => $recordings,
            'materials' => $materials,
            'storage_info' => [
                'disk' => config('filesystems.default', 'public'),
                'root_path' => config('filesystems.disks.public.root'),
                'volume_persistent' => ! empty(env('RAILWAY_VOLUME_MOUNT_PATH')),
            ],
        ]);
    }

    /**
     * Upload a live or pre-recorded session video directly to persistent storage (Railway Volume / S3).
     */
    public function uploadSessionRecording(Request $request, string $sessionId, CacheManagerService $cache): JsonResponse
    {
        $teacher = $request->user();
        $session = ClassroomSession::where('session_id', $sessionId)
            ->where('user_id', $teacher->id)
            ->first();

        $validated = $request->validate([
            'video_file' => 'required|file|mimetypes:video/webm,video/mp4,video/iso.segment,video/quicktime,video/x-matroska,video/ogg,video/x-m4v,video/3gpp,video/x-flv,video/mp2t,audio/webm,audio/mp4,audio/ogg,application/mp4,application/x-matroska,application/octet-stream|max:524288',
            'title' => 'required|string|max:200',
            'description' => 'nullable|string',
            'cohort_id' => 'nullable|integer|exists:study_cohorts,id',
            'duration_seconds' => 'nullable|integer|min:0',
            'save_mode' => 'nullable|string|in:cloud_library,live_capture,uploaded_file,external_link',
            'is_published' => 'nullable|boolean',
        ]);

        $cohortId = $validated['cohort_id'] ?? $session?->cohort_id;
        if ($cohortId) {
            StudyCohort::where('id', $cohortId)
                ->where('teacher_id', $teacher->id)
                ->firstOrFail();
        }

        if (! $session) {
            $isManualLibraryUpload = str_starts_with($sessionId, 'LIB_');
            $session = ClassroomSession::create([
                'session_id' => $sessionId,
                'user_id' => $teacher->id,
                'cohort_id' => $cohortId,
                'title' => $validated['title'],
                'status' => $isManualLibraryUpload ? ClassroomSession::STATUS_ENDED : ClassroomSession::STATUS_ACTIVE,
                'started_at' => now(),
                'ended_at' => $isManualLibraryUpload ? now() : null,
            ]);
        }

        $file = $request->file('video_file');
        $recordingCode = SessionRecording::generateUniqueRecordingCode();
        $clientMime = strtolower((string) ($file->getClientMimeType() ?: $file->getMimeType() ?: ''));
        $ext = strtolower($file->getClientOriginalExtension() ?: '');
        if ($ext === '') {
            $ext = str_contains($clientMime, 'mp4') ? 'mp4' : 'webm';
        }
        if (! in_array($ext, ['webm', 'mp4', 'mov', 'mkv', 'm4v', 'ogg'], true)) {
            $ext = str_contains($clientMime, 'mp4') ? 'mp4' : 'webm';
        }

        $folder = 'recordings/cohort_' . ($cohortId ?? 'general') . '/' . $session->session_id;
        $storedPath = $file->storeAs($folder, "{$recordingCode}.{$ext}", 'public');

        $recording = SessionRecording::create([
            'recording_code' => $recordingCode,
            'classroom_session_id' => $session->id,
            'cohort_id' => $cohortId,
            'teacher_id' => $teacher->id,
            'title' => $validated['title'],
            'description' => $validated['description'] ?? null,
            'video_storage_path' => $storedPath,
            'storage_disk' => 'public',
            'save_mode' => $validated['save_mode'] ?? 'live_capture',
            'mime_type' => $file->getClientMimeType() ?: ($ext === 'mp4' ? 'video/mp4' : 'video/webm'),
            'processing_status' => 'ready',
            'duration_seconds' => (int) ($validated['duration_seconds'] ?? 0),
            'file_size_bytes' => $file->getSize(),
            'is_published' => $request->has('is_published') ? $request->boolean('is_published') : true,
        ]);

        $cache->invalidateTeacher($teacher->id);
        $this->notifyEnrolledLibraryStudents($recording, $cache);
        ProcessVideoRecordingJob::dispatch($recording->id);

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
}
