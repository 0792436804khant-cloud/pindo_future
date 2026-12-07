<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\Role;
use App\Services\NotificationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;

class NotificationController extends Controller
{
    /**
     * Get user notifications with unread count.
     */
    public function index(Request $request): JsonResponse
    {
        $validated = $request->validate([
            // Incremental polling: only notifications newer than the last one the app already has.
            'after_id' => ['sometimes', 'integer', 'min:0'],
            'limit' => ['sometimes', 'integer', 'min:1', 'max:100'],
        ]);

        $user = $request->user();
        $afterId = (int) ($validated['after_id'] ?? 0);

        $unreadCount = AppNotification::forUser($user->id)
            ->unread()
            ->count();

        $notifications = AppNotification::forUser($user->id)
            ->when($afterId > 0, fn ($q) => $q->where('id', '>', $afterId))
            ->orderBy('id', 'desc')
            ->limit((int) ($validated['limit'] ?? 50))
            ->get()
            ->map(fn (AppNotification $n) => $n->toApiArray());

        return response()->json([
            'status' => 'success',
            'unread_count' => $unreadCount,
            'latest_id' => (int) (AppNotification::forUser($user->id)->max('id') ?? 0),
            'total_count' => $notifications->count(),
            'data' => $notifications,
        ]);
    }

    /**
     * Dismiss (delete) one notification from the user's center.
     */
    public function destroy(Request $request, int $id): JsonResponse
    {
        $deleted = AppNotification::where('id', $id)
            ->where('user_id', $request->user()->id)
            ->delete();

        abort_unless($deleted > 0, 404, 'Notification not found.');

        return response()->json([
            'status' => 'success',
            'unread_count' => AppNotification::forUser($request->user()->id)->unread()->count(),
        ]);
    }

    /**
     * Clear all read notifications of the user.
     */
    public function clearRead(Request $request): JsonResponse
    {
        $deleted = AppNotification::forUser($request->user()->id)->whereNotNull('read_at')->delete();

        return response()->json(['status' => 'success', 'deleted_count' => $deleted]);
    }

    /**
     * Mark a single notification as read.
     */
    public function markAsRead(Request $request, int $id): JsonResponse
    {
        $user = $request->user();

        $notification = AppNotification::where('id', $id)
            ->where('user_id', $user->id)
            ->firstOrFail();

        $notification->markAsRead();

        return response()->json([
            'status' => 'success',
            'unread_count' => AppNotification::forUser($user->id)->unread()->count(),
            'message' => 'Notification marked as read.',
            'id' => $notification->id,
            'read_at' => $notification->read_at?->toIso8601String(),
        ]);
    }

    /**
     * Mark all notifications as read for current user.
     */
    public function markAllAsRead(Request $request): JsonResponse
    {
        $user = $request->user();

        $updatedCount = AppNotification::forUser($user->id)
            ->unread()
            ->update(['read_at' => now()]);

        return response()->json([
            'status' => 'success',
            'message' => 'All notifications marked as read.',
            'updated_count' => $updatedCount,
        ]);
    }

    /**
     * Broadcast a live classroom alert to all cohort/course students.
     */
    public function broadcastSessionLive(
        Request $request,
        string $sessionId,
        NotificationService $notificationService
    ): JsonResponse {
        $user = $request->user();

        $session = ClassroomSession::where('session_id', $sessionId)->firstOrFail();

        // Ensure only host teacher or admin can broadcast
        if ($session->user_id !== $user->id && !$user->hasRole(Role::ADMIN)) {
            return response()->json([
                'status' => 'error',
                'message' => 'Unauthorized. Only the session host teacher can trigger live alerts.',
            ], 403);
        }

        $notifiedCount = $notificationService->notifySessionLive($session);

        return response()->json([
            'status' => 'success',
            'message' => "Live alerts broadcasted to {$notifiedCount} recipients.",
            'session_id' => $session->session_id,
            'recipients_count' => $notifiedCount,
        ]);
    }
}
