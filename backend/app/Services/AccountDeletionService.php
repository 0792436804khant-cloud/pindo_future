<?php

namespace App\Services;

use App\Models\CaseMessage;
use App\Models\GuardianNote;
use App\Models\Order;
use App\Models\ParentStudent;
use App\Models\User;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

/**
 * Permanently deletes a user's account and personal data. Used by the in-app "delete account"
 * option and by the public deletion page that Google Play requires (/account/delete).
 */
class AccountDeletionService
{
    /** Administration accounts are closed by the platform owner, never self-deleted. */
    public function canSelfDelete(User $user): bool
    {
        return ! $user->isSuperAdmin() && ! $user->isStaff();
    }

    public function delete(User $user): void
    {
        $user->tokens()->delete();

        // Uploaded payment receipts are files on disk: the order rows cascade, the images must go too.
        $receiptFiles = Order::where('user_id', $user->id)
            ->whereNotNull('receipt_image_path')
            ->pluck('receipt_image_path')
            ->merge(CaseMessage::imagesOf($user))
            ->map(fn ($path) => ltrim((string) $path, '/'))
            ->filter(fn ($path) => str_starts_with($path, 'receipts/') && ! str_contains($path, '..'))
            ->values()
            ->all();

        DB::transaction(function () use ($user) {
            ParentStudent::where('parent_id', $user->id)
                ->orWhere('student_id', $user->id)
                ->delete();

            GuardianNote::where('student_id', $user->id)
                ->orWhere('author_id', $user->id)
                ->delete();

            $user->roles()->detach();

            // Rows owned by the user (cohort enrolments, receipts, messages, ...) cascade with it.
            $user->delete();
        });

        if ($receiptFiles !== []) {
            Storage::disk('public')->delete($receiptFiles);
        }
    }
}
