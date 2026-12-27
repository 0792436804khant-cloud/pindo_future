<?php

namespace App\Services\Support;

use App\Models\AppNotification;
use App\Models\CaseMessage;
use App\Models\ContentReport;
use App\Models\Role;
use App\Models\SupportCase;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/** Messages between a user and the administration, about a support case or about a report. */
class CaseConversation
{
    /** Under receipts/, which the web server never serves directly. */
    public const FOLDER = 'receipts/cases';

    private const MAX_MESSAGES = 200;

    public function add(SupportCase|ContentReport $case, User $sender, bool $fromStaff, ?string $body, ?UploadedFile $image = null): CaseMessage
    {
        $body = trim((string) $body);
        if ($body === '' && ! $image) {
            throw new AdminActionException('اكتب رسالة أو أرفق صورة.');
        }
        if (! $case->isOpen()) {
            throw new AdminActionException('أُغلقت هذه المحادثة. افتح طلباً جديداً إن بقيت المشكلة.');
        }
        if ($case->messages()->count() >= self::MAX_MESSAGES) {
            throw new AdminActionException('بلغت هذه المحادثة حدها الأقصى من الرسائل.');
        }

        $path = $image ? $this->store($image) : null;
        try {
            return $case->messages()->create([
                'sender_id' => $sender->id,
                'from_staff' => $fromStaff,
                'body' => $body !== '' ? $body : null,
                'image_path' => $path,
            ]);
        } catch (\Throwable $e) {
            if ($path) {
                Storage::disk('public')->delete($path);
            }
            throw $e;
        }
    }

    /** Tells the user about an answer or a decision; the app opens the conversation from it. */
    public function tellUser(SupportCase|ContentReport $case, string $title, string $body): void
    {
        $isReport = $case instanceof ContentReport;
        AppNotification::create([
            'user_id' => $isReport ? $case->reporter_id : $case->user_id,
            'type' => 'support_case',
            'title' => $title,
            'body' => Str::limit($body, 300),
            'data' => ['case_type' => $isReport ? 'report' : 'case', 'case_id' => $case->id]
                + ($isReport ? [] : ['order_id' => $case->order_id]),
        ]);
    }

    public function tellStaff(string $permission, string $title, string $body, array $data): void
    {
        User::whereIn('role', [Role::ADMIN, Role::STAFF])->get()
            ->filter(fn (User $user) => ! $user->isSuspended() && $user->hasAdminPermission($permission))
            ->each(fn (User $user) => AppNotification::create([
                'user_id' => $user->id,
                'type' => 'support_case_staff',
                'title' => $title,
                'body' => Str::limit($body, 300),
                'data' => $data,
            ]));
    }

    private function store(UploadedFile $image): string
    {
        $path = $image->isValid() ? Storage::disk('public')->putFile(self::FOLDER, $image) : false;

        return $path ?: throw new AdminActionException('تعذر حفظ الصورة. أعد إرسالها.', 500);
    }
}
