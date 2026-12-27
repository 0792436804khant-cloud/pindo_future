<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Concerns\AuthorizesClassroomParticipants;
use App\Http\Controllers\Controller;
use App\Models\ClassroomSession;
use App\Models\ClassroomWhiteboardSnapshot;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class WhiteboardSnapshotController extends Controller
{
    use AuthorizesClassroomParticipants;

    /** A long class fills a few megabytes; more is a mistake or an abuse. */
    private const MAX_BYTES = 20 * 1024 * 1024;

    /**
     * Get the latest active whiteboard vector state for a classroom session.
     */
    public function getLatest(string $sessionId): JsonResponse
    {
        $this->authorizeReadAccess($sessionId);

        $snapshot = ClassroomWhiteboardSnapshot::where('session_id', $sessionId)
            ->with('author:id,name,role')
            ->orderBy('version', 'desc')
            ->first();

        if (!$snapshot) {
            return response()->json([
                'status' => 'success',
                'session_id' => $sessionId,
                'has_snapshot' => false,
                'snapshot' => null,
            ]);
        }

        return response()->json([
            'status' => 'success',
            'session_id' => $sessionId,
            'has_snapshot' => true,
            'snapshot' => [
                'id' => $snapshot->id,
                'snapshot_title' => $snapshot->snapshot_title,
                'version' => $snapshot->version,
                'stroke_count' => $snapshot->stroke_count,
                'vector_data' => $snapshot->vector_data,
                'thumbnail_url' => $snapshot->thumbnail_url,
                'author' => [
                    'id' => $snapshot->author?->id,
                    'name' => $snapshot->author?->name,
                    'role' => $snapshot->author?->role,
                ],
                'created_at' => $snapshot->created_at->toIso8601String(),
                'updated_at' => $snapshot->updated_at->toIso8601String(),
            ],
        ]);
    }

    /**
     * Save/Publish a vector snapshot of the whiteboard state.
     */
    public function store(Request $request, string $sessionId): JsonResponse
    {
        $validated = $request->validate([
            'vector_data' => 'required|array|max:20000',
            'snapshot_title' => 'nullable|string|max:150',
            'stroke_count' => 'nullable|integer|min:0',
            'thumbnail_url' => 'nullable|string|max:500',
        ]);

        if (strlen($request->getContent()) > self::MAX_BYTES) {
            return response()->json(['status' => 'error', 'message' => 'السبورة كبيرة جداً ولا يمكن حفظها دفعة واحدة. امسح صفحة ثم أعد الحفظ.'], 422);
        }

        $classroomSession = ClassroomSession::where('session_id', $sessionId)->first();
        $user = $request->user();

        if (! $classroomSession) {
            return response()->json([
                'status' => 'error',
                'message' => 'Classroom session not found.',
            ], 404);
        }

        if ($classroomSession->user_id !== $user->id && ! $user->hasRole(\App\Models\Role::ADMIN)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Only the session instructor can publish whiteboard snapshots.',
            ], 403);
        }

        $vectorData = $validated['vector_data'];
        $strokeCount = $validated['stroke_count'] ?? count($vectorData);

        $snapshot = DB::transaction(function () use ($classroomSession, $sessionId, $user, $validated, $vectorData, $strokeCount) {
            // One save at a time per class, so that two never get the same version.
            ClassroomSession::whereKey($classroomSession->id)->lockForUpdate()->first();
            $newVersion = 1 + (int) ClassroomWhiteboardSnapshot::where('session_id', $sessionId)->max('version');

            return ClassroomWhiteboardSnapshot::create([
                'session_id' => $sessionId,
                'classroom_session_id' => $classroomSession->id,
                'author_id' => $user->id,
                'snapshot_title' => $validated['snapshot_title'] ?? "Whiteboard Lecture Notes v{$newVersion}",
                'vector_data' => $vectorData,
                'stroke_count' => $strokeCount,
                'version' => $newVersion,
                'thumbnail_url' => $validated['thumbnail_url'] ?? null,
            ]);
        });

        return response()->json([
            'status' => 'success',
            'message' => 'Whiteboard snapshot saved successfully.',
            'snapshot' => [
                'id' => $snapshot->id,
                'snapshot_title' => $snapshot->snapshot_title,
                'version' => $snapshot->version,
                'stroke_count' => $snapshot->stroke_count,
                'author_name' => $user->name,
                'created_at' => $snapshot->created_at->toIso8601String(),
            ],
        ], 201);
    }

    /**
     * Get snapshot revision history for lecture slide navigation.
     */
    public function history(string $sessionId): JsonResponse
    {
        $this->authorizeReadAccess($sessionId);

        $snapshots = ClassroomWhiteboardSnapshot::where('session_id', $sessionId)
            ->with('author:id,name')
            ->orderBy('version', 'desc')
            ->limit(20)
            ->get()
            ->map(function (ClassroomWhiteboardSnapshot $s) {
                return [
                    'id' => $s->id,
                    'snapshot_title' => $s->snapshot_title,
                    'version' => $s->version,
                    'stroke_count' => $s->stroke_count,
                    'author_name' => $s->author?->name ?? 'Instructor',
                    'created_at' => $s->created_at->toIso8601String(),
                ];
            });

        return response()->json([
            'status' => 'success',
            'session_id' => $sessionId,
            'snapshots' => $snapshots,
        ]);
    }

    /**
     * Whiteboard notes belong to the session: same audience as its chat (instructor, admins,
     * active cohort members / enrolled students). Unknown sessions are a 404, not an empty board.
     */
    private function authorizeReadAccess(string $sessionId): void
    {
        $session = ClassroomSession::where('session_id', $sessionId)->first();
        abort_unless($session, 404, 'Classroom session not found.');

        $this->authorizeSessionParticipant($session);
    }
}
