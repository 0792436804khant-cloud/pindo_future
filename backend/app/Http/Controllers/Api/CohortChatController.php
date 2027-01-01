<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\ClassroomSession;
use App\Models\CohortChatMessage;
use App\Models\CohortMember;
use App\Models\CohortMessageRead;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Chat\CohortChatFeed;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

class CohortChatController extends Controller
{
    /** Only http(s) links or files previously stored by this API under /storage/. */
    private const SAFE_URL_PATTERN = '#^(https?://[^\s<>"]+|/storage/chat_(media|files)/[A-Za-z0-9._-]+)$#i';

    private const ALLOWED_IMAGE_EXTENSIONS = ['jpg', 'jpeg', 'png', 'webp', 'gif'];

    /** Documents, images and audio/video only: never HTML, SVG, scripts or executables. */
    private const ALLOWED_FILE_EXTENSIONS = [
        'pdf', 'doc', 'docx', 'ppt', 'pptx', 'xls', 'xlsx', 'txt', 'zip', 'rar',
        'jpg', 'jpeg', 'png', 'webp', 'gif', 'mp3', 'm4a', 'ogg', 'wav', 'mp4',
    ];

    /** Different emojis on one message. */
    private const MAX_REACTIONS = 24;

    /**
     * List all cohort chat rooms accessible to the authenticated teacher, student, or admin.
     * Includes persisted last message preview, unread count, members count, and live broadcast flag.
     */
    public function rooms(Request $request, CohortChatFeed $feed): JsonResponse
    {
        $user = $request->user();
        $roleStr = is_string($user->role) ? $user->role : ($user->role?->value ?? 'student');

        if ($roleStr === 'admin') {
            $cohorts = StudyCohort::query()->orderByDesc('updated_at')->get();
        } elseif ($roleStr === 'teacher') {
            $cohorts = StudyCohort::where('teacher_id', $user->id)
                ->orderByDesc('updated_at')
                ->get();
        } else {
            $cohorts = StudyCohort::whereHas('members', function ($q) use ($user) {
                $q->where('student_id', $user->id)->where('status', 'active');
            })->orderByDesc('updated_at')->get();
        }

        // Single batch lookup instead of querying ClassroomSession per cohort inside loop
        $cohortIds = $cohorts->pluck('id')->all();
        $liveCohortIds = ! empty($cohortIds)
            ? ClassroomSession::whereIn('cohort_id', $cohortIds)
                ->where('status', ClassroomSession::STATUS_ACTIVE)
                ->get()
                ->filter(fn (ClassroomSession $s) => $s->isEffectivelyLive())
                ->pluck('cohort_id')
                ->flip()
                ->all()
            : [];

        $newest = $feed->newestMessages($cohortIds);
        $unread = $feed->unreadCounts($cohortIds, $user->id);
        $members = CohortMember::whereIn('cohort_id', $cohortIds)->where('status', 'active')
            ->groupBy('cohort_id')->selectRaw('cohort_id, count(*) as members')->pluck('members', 'cohort_id');

        $rooms = $cohorts->map(function (StudyCohort $cohort) use ($newest, $unread, $members, $liveCohortIds) {
            $latestMsg = $newest->get($cohort->id);
            $unreadCount = (int) $unread->get($cohort->id, 0);
            $totalMembersCount = (int) $members->get($cohort->id, 0) + ($cohort->teacher_id ? 1 : 0);

            $isLiveNow = isset($liveCohortIds[$cohort->id]);

            $previewText = null;
            if ($latestMsg) {
                $previewText = trim((string) ($latestMsg->text ?? ''));
                if ($previewText === '' && $latestMsg->message_type === 'image') {
                    $previewText = '📷 صورة مرفقة';
                } elseif ($previewText === '' && $latestMsg->file_name) {
                    $previewText = '📄 ' . $latestMsg->file_name;
                } elseif ($previewText === '' && $latestMsg->link_url) {
                    $previewText = '🔗 ' . ($latestMsg->link_title ?: $latestMsg->link_url);
                }
            }

            return [
                'cohort_id' => (string) $cohort->id,
                'cohort_code' => $cohort->cohort_code,
                'cohort_name' => $cohort->name,
                'subject' => $cohort->subject ?? 'مادة دراسية',
                'academic_level' => $cohort->academic_level ?? 'ثانوي / متوسط',
                'last_message_text' => $previewText,
                'last_message_sender' => $latestMsg?->sender?->name,
                'last_message_time' => $latestMsg?->created_at?->locale('ar')->diffForHumans(),
                'last_message_at' => $latestMsg?->created_at?->toIso8601String(),
                'unread_count' => $unreadCount,
                'members_count' => $totalMembersCount,
                'is_live_now' => $isLiveNow,
            ];
        })->sortByDesc(function (array $room) {
            return $room['last_message_at'] ?? '';
        })->values();

        return response()->json([
            'status' => 'success',
            'data' => [
                'total_unread' => $rooms->sum('unread_count'),
                'rooms' => $rooms,
            ],
        ]);
    }

    /**
     * List cohort chat messages, mark incoming messages delivered+read by the
     * current user, and include full social-style delivery/read receipt telemetry.
     */
    public function index(string $cohortIdentifier, Request $request, CohortChatFeed $feed): JsonResponse
    {
        $validated = $request->validate([
            // The version of the room the app already has: the answer is one line when nothing changed.
            'known_version' => ['sometimes', 'nullable', 'string', 'max:40'],
            // "counts": the names of the readers are asked for separately (see readers()).
            'receipts' => ['sometimes', 'string', 'in:counts,names'],
        ]);
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);

        $version = $feed->version($cohort->id);
        if (($validated['known_version'] ?? null) === $version) {
            return response()->json(['status' => 'success', 'data' => ['unchanged' => true, 'version' => $version]]);
        }

        $feed->markRead($cohort, $user, $version);

        $messages = $feed->latest($cohort);
        $mine = $messages->where('sender_id', $user->id);
        $membersCount = $feed->membersCount($cohort);
        $readCounts = $feed->readCounts($cohort, $mine);

        // Apps up to 1.0.28 show the names from this list.
        $withNames = ($validated['receipts'] ?? 'names') === 'names' && $mine->isNotEmpty();
        $participants = $withNames ? $feed->participants($cohort) : collect();
        $reads = $withNames
            ? CohortMessageRead::whereIn('message_id', $mine->pluck('id'))->toBase()->get(['message_id', 'user_id', 'read_at'])->groupBy('message_id')
            : collect();

        return response()->json([
            'status' => 'success',
            'data' => [
                'cohort_id' => $cohort->id,
                'cohort_code' => $cohort->cohort_code,
                'cohort_name' => $cohort->name,
                'members_count' => $membersCount,
                'version' => $version,
                'messages' => $messages->map(fn (CohortChatMessage $m) => $this->formatMessage(
                    $m,
                    $cohort,
                    $user->id,
                    max(0, $membersCount - 1),
                    $readCounts->get($m->id, 0),
                    $withNames && $m->sender_id === $user->id ? $feed->readers($m, $participants, $reads->get($m->id, collect())) : null,
                )),
            ],
        ]);
    }

    /**
     * Who has read one message: for its sender and for the teacher of the cohort.
     */
    public function readers(string $cohortIdentifier, int $messageId, Request $request, CohortChatFeed $feed): JsonResponse
    {
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);
        $message = CohortChatMessage::where('cohort_id', $cohort->id)->findOrFail($messageId);
        abort_unless($message->sender_id === $user->id || $cohort->teacher_id === $user->id, 403);

        return response()->json([
            'status' => 'success',
            'data' => $feed->readers($message, $feed->participants($cohort), $message->reads()->toBase()->get(['user_id', 'read_at'])),
        ]);
    }

    /**
     * Send a new message to the cohort chat room.
     */
    public function store(string $cohortIdentifier, Request $request, CohortChatFeed $feed): JsonResponse
    {
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);

        // Users often paste links without a scheme ("www.site.dz"): normalize to https before validating.
        $rawLink = trim((string) $request->input('link_url', ''));
        if ($rawLink !== '' && ! preg_match('#^(https?://|/)#i', $rawLink) && ! str_contains($rawLink, ':')) {
            $request->merge(['link_url' => 'https://' . $rawLink]);
        }

        $validated = $request->validate([
            'text' => ['nullable', 'string', 'max:5000'],
            'message_type' => ['nullable', 'in:text,image,link,file'],
            'image_url' => ['nullable', 'string', 'max:500', 'regex:' . self::SAFE_URL_PATTERN],
            'image_base64' => ['nullable', 'string', 'max:14000000'],
            'file_base64' => ['nullable', 'string', 'max:28000000'],
            'image' => ['nullable', 'file', 'mimes:jpg,jpeg,png,webp,gif', 'max:10240'],
            'file' => ['nullable', 'file', 'mimes:' . implode(',', self::ALLOWED_FILE_EXTENSIONS), 'max:20480'],
            'link_url' => ['nullable', 'string', 'max:500', 'regex:' . self::SAFE_URL_PATTERN],
            'link_title' => ['nullable', 'string', 'max:255'],
            'file_name' => ['nullable', 'string', 'max:255'],
            'file_size_bytes' => ['nullable', 'integer'],
        ]);

        $imageUrl = $validated['image_url'] ?? null;
        $linkUrl = $validated['link_url'] ?? null;
        $fileName = $validated['file_name'] ?? null;
        $fileSize = $validated['file_size_bytes'] ?? null;

        if ($request->hasFile('image') && $request->file('image')->isValid()) {
            $path = Storage::disk('public')->putFile('chat_media', $request->file('image'));
            if ($path) {
                $imageUrl = '/storage/' . $path;
                $fileName = $fileName ?: $request->file('image')->getClientOriginalName();
                $fileSize = $fileSize ?: $request->file('image')->getSize();
            }
        } elseif (! empty($validated['image_base64'])) {
            $raw = $validated['image_base64'];
            if (str_contains($raw, ',')) {
                $raw = substr($raw, strpos($raw, ',') + 1);
            }
            $decoded = base64_decode($raw, true);
            if ($decoded !== false && strlen($decoded) > 0) {
                $ext = $this->resolveSafeUploadExtension($decoded, self::ALLOWED_IMAGE_EXTENSIONS);
                $path = 'chat_media/' . Str::uuid() . '.' . $ext;
                Storage::disk('public')->put($path, $decoded);
                $imageUrl = '/storage/' . $path;
                $fileSize = $fileSize ?: strlen($decoded);
            }
        }

        if ($request->hasFile('file') && $request->file('file')->isValid()) {
            $path = Storage::disk('public')->putFile('chat_files', $request->file('file'));
            if ($path) {
                $linkUrl = '/storage/' . $path;
                $fileName = $fileName ?: $request->file('file')->getClientOriginalName();
                $fileSize = $fileSize ?: $request->file('file')->getSize();
            }
        } elseif (! empty($validated['file_base64'])) {
            $raw = $validated['file_base64'];
            if (str_contains($raw, ',')) {
                $raw = substr($raw, strpos($raw, ',') + 1);
            }
            $decoded = base64_decode($raw, true);
            if ($decoded !== false && strlen($decoded) > 0) {
                $ext = $this->resolveSafeUploadExtension($decoded, self::ALLOWED_FILE_EXTENSIONS);
                $path = 'chat_files/' . Str::uuid() . '.' . $ext;
                Storage::disk('public')->put($path, $decoded);
                $linkUrl = '/storage/' . $path;
                $fileSize = $fileSize ?: strlen($decoded);
            }
        }

        $roleStr = is_string($user->role) ? $user->role : ($user->role?->value ?? 'student');
        $msg = CohortChatMessage::create([
            'cohort_id' => $cohort->id,
            'sender_id' => $user->id,
            'sender_role' => $cohort->teacher_id === $user->id ? 'teacher' : $roleStr,
            'text' => $validated['text'] ?? '',
            'message_type' => $validated['message_type'] ?? 'text',
            'image_url' => $imageUrl,
            'link_url' => $linkUrl,
            'link_title' => $validated['link_title'] ?? null,
            'file_name' => $fileName,
            'file_size_bytes' => $fileSize,
            'reactions' => [],
        ]);

        $msg->load('sender:id,name,role');
        $participants = $feed->participants($cohort);

        return response()->json([
            'status' => 'success',
            'data' => $this->formatMessage($msg, $cohort, $user->id, max(0, $participants->count() - 1), 0, $feed->readers($msg, $participants, collect())),
        ], 201);
    }

    /**
     * Explicitly acknowledge delivery or read of a specific message.
     */
    public function markRead(string $cohortIdentifier, int $messageId, Request $request): JsonResponse
    {
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);

        $msg = CohortChatMessage::where('cohort_id', $cohort->id)->findOrFail($messageId);
        if ($msg->sender_id !== $user->id) {
            $now = now();
            CohortMessageRead::upsert(
                [['message_id' => $msg->id, 'user_id' => $user->id, 'delivered_at' => $now, 'read_at' => $now]],
                ['message_id', 'user_id'],
                ['updated_at'],
            );
        }

        return response()->json(['status' => 'success']);
    }

    /**
     * Toggle emoji reaction on a cohort chat message.
     */
    public function toggleReaction(string $cohortIdentifier, int $messageId, Request $request): JsonResponse
    {
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);

        $validated = $request->validate([
            'emoji' => ['required', 'string', 'max:16'],
        ]);

        // One at a time, otherwise two people who react together erase each other's emoji.
        $reactions = DB::transaction(function () use ($cohort, $messageId, $validated) {
            $msg = CohortChatMessage::where('cohort_id', $cohort->id)->lockForUpdate()->findOrFail($messageId);
            $reactions = is_array($msg->reactions) ? $msg->reactions : [];
            if (in_array($validated['emoji'], $reactions, true)) {
                $reactions = array_values(array_diff($reactions, [$validated['emoji']]));
            } elseif (count($reactions) < self::MAX_REACTIONS) {
                $reactions[] = $validated['emoji'];
            }
            $msg->update(['reactions' => $reactions]);

            return $reactions;
        });

        return response()->json([
            'status' => 'success',
            'data' => ['reactions' => $reactions],
        ]);
    }

    /**
     * Toggle pin status on a message (teacher only).
     */
    public function togglePin(string $cohortIdentifier, int $messageId, Request $request): JsonResponse
    {
        $user = $request->user();
        $cohort = $this->resolveAuthorizedCohort($cohortIdentifier, $user);
        abort_unless($cohort->teacher_id === $user->id, 403);

        $msg = CohortChatMessage::where('cohort_id', $cohort->id)->findOrFail($messageId);
        $msg->update(['is_pinned' => ! $msg->is_pinned]);

        return response()->json([
            'status' => 'success',
            'data' => ['is_pinned' => $msg->is_pinned],
        ]);
    }

    private function resolveAuthorizedCohort(string $cohortIdentifier, User $user): StudyCohort
    {
        $cohort = StudyCohort::where('cohort_code', $cohortIdentifier)
            ->when(is_numeric($cohortIdentifier), fn ($q) => $q->orWhere('id', (int) $cohortIdentifier))
            ->first();

        if (! $cohort && str_starts_with($cohortIdentifier, 'SES_')) {
            $session = ClassroomSession::where('session_id', $cohortIdentifier)->first();
            if ($session && $session->cohort_id) {
                $cohort = StudyCohort::find($session->cohort_id);
            }
        }

        if (! $cohort) {
            abort(404, 'لم يتم العثور على الفوج المطلوب.');
        }

        $isTeacher = $cohort->teacher_id === $user->id;
        $isMember = $cohort->hasStudent($user->id);
        $roleStr = is_string($user->role) ? $user->role : ($user->role?->value ?? 'student');
        $isAdmin = $roleStr === 'admin';

        abort_unless($isTeacher || $isMember || $isAdmin, 403, 'غير مصرح لك بالوصول إلى محادثة هذا الفوج.');

        return $cohort;
    }

    /** @param array{read_by: list<array<string, mixed>>, unread_by: list<array<string, mixed>>}|null $readers */
    private function formatMessage(
        CohortChatMessage $m,
        StudyCohort $cohort,
        int $currentUserId,
        int $recipients,
        int $readCount,
        ?array $readers,
    ): array {
        return [
            'id' => (string) $m->id,
            'cohort_id' => (string) $cohort->id,
            'cohort_code' => $cohort->cohort_code,
            'cohort_name' => $cohort->name,
            'sender_id' => (string) $m->sender_id,
            'sender_name' => $m->sender?->name ?? 'عضو',
            'sender_role' => $m->sender_role,
            'text' => $m->text ?? '',
            'message_type' => $m->message_type,
            'image_url' => $m->image_url,
            'link_url' => $m->link_url,
            'link_title' => $m->link_title,
            'file_name' => $m->file_name,
            'file_size_bytes' => $m->file_size_bytes,
            'is_pinned' => (bool) $m->is_pinned,
            'reactions' => $m->reactions ?? [],
            'timestamp' => $m->created_at?->toIso8601String(),
            'is_mine' => $m->sender_id === $currentUserId,
            'delivery_status' => $readCount > 0 ? 'read' : 'sent',
            'delivered_count' => $readCount,
            'read_count' => $readCount,
            'total_recipients' => $recipients,
            'read_by' => $readers['read_by'] ?? [],
            'unread_by' => $readers['unread_by'] ?? [],
        ];
    }

    /**
     * Derive the stored extension from the decoded bytes (never from the client file name)
     * and refuse anything outside the allow-list, e.g. .php or .html disguised as attachments.
     */
    private function resolveSafeUploadExtension(string $bytes, array $allowed): string
    {
        $mime = (new \finfo(FILEINFO_MIME_TYPE))->buffer($bytes) ?: 'application/octet-stream';
        $map = [
            'image/jpeg' => 'jpg', 'image/png' => 'png', 'image/webp' => 'webp', 'image/gif' => 'gif',
            'application/pdf' => 'pdf', 'text/plain' => 'txt',
            'application/msword' => 'doc',
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document' => 'docx',
            'application/vnd.ms-powerpoint' => 'ppt',
            'application/vnd.openxmlformats-officedocument.presentationml.presentation' => 'pptx',
            'application/vnd.ms-excel' => 'xls',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' => 'xlsx',
            'application/zip' => 'zip', 'application/x-rar' => 'rar', 'application/vnd.rar' => 'rar',
            'audio/mpeg' => 'mp3', 'audio/mp4' => 'm4a', 'audio/x-m4a' => 'm4a', 'audio/ogg' => 'ogg',
            'audio/wav' => 'wav', 'audio/x-wav' => 'wav', 'video/mp4' => 'mp4',
        ];

        $ext = $map[$mime] ?? null;
        if ($ext === null || ! in_array($ext, $allowed, true)) {
            throw \Illuminate\Validation\ValidationException::withMessages([
                'file' => ['نوع الملف غير مسموح به في المحادثة.'],
            ]);
        }

        return $ext;
    }
}
