<?php

namespace App\Services\Admin;

use App\Models\AdminUserNote;
use App\Models\AppNotification;
use App\Models\User;
use Illuminate\Database\QueryException;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Str;

/** Account-level actions: suspend, reactivate, internal notes, password reset, deletion. */
class UserAdminService
{
    public function __construct(
        private readonly AuditLogger $audit,
        private readonly TeacherReviewService $teachers,
    ) {}

    public function suspend(User $user, string $reason, User $actor, string $permission = 'users.suspend'): User
    {
        $reason = TeacherReviewService::requireReason($reason);
        $this->guard($actor, $user);
        if ($user->isSuspended()) {
            throw new AdminActionException('الحساب مجمّد مسبقاً.');
        }

        $user->forceFill([
            'suspended_at' => now(),
            'suspension_reason' => $reason,
            'suspended_by' => $actor->id,
        ])->save();

        // Sign the account out of every device immediately.
        $user->tokens()->delete();

        $this->audit->log('user.suspended', $user, ['suspended_at' => null], ['suspended_at' => $user->suspended_at], $reason, $permission, $actor);

        return $user;
    }

    public function reactivate(User $user, string $reason, User $actor, string $permission = 'users.suspend'): User
    {
        $reason = TeacherReviewService::requireReason($reason);
        $this->guard($actor, $user);
        $before = ['suspended_at' => $user->suspended_at, 'suspension_reason' => $user->suspension_reason];

        $user->forceFill(['suspended_at' => null, 'suspension_reason' => null, 'suspended_by' => null])->save();

        AppNotification::create([
            'user_id' => $user->id,
            'type' => 'account_reactivated',
            'title' => 'تمت إعادة تفعيل حسابك ✅',
            'body' => 'يمكنك الآن استعمال حسابك على منصة بيندو فيوتشر بشكل عادي.',
        ]);

        $this->audit->log('user.reactivated', $user, $before, ['suspended_at' => null], $reason, $permission, $actor);

        return $user;
    }

    public function addNote(User $user, string $body, User $actor): AdminUserNote
    {
        $body = trim($body);
        if ($body === '') {
            throw new AdminActionException('الملاحظة فارغة.');
        }
        $note = AdminUserNote::create(['user_id' => $user->id, 'author_id' => $actor->id, 'body' => $body]);
        $this->audit->log('user.note_added', $user, after: ['note' => Str::limit($body, 200)], permission: 'users.notes', actor: $actor);

        return $note;
    }

    /** Sets a random temporary password, signs out every device and returns it once to the staff member. */
    public function resetPassword(User $user, string $reason, User $actor): string
    {
        $reason = TeacherReviewService::requireReason($reason);
        $this->guard($actor, $user);
        if ($user->isSuperAdmin() || ($user->isStaff() && ! $actor->isSuperAdmin())) {
            throw new AdminActionException('لا يمكن إعادة تعيين كلمة سر حساب إداري من هنا.', 403);
        }

        $temporary = Str::upper(Str::random(4)) . '-' . random_int(100000, 999999);
        $user->forceFill(['password' => Hash::make($temporary)])->save();
        $user->tokens()->delete();

        $this->audit->log('user.password_reset', $user, reason: $reason, permission: 'users.reset_password', actor: $actor);

        return $temporary;
    }

    public function delete(User $user, string $reason, User $actor): void
    {
        $reason = TeacherReviewService::requireReason($reason);
        if (! $actor->isSuperAdmin()) {
            throw new AdminActionException('حذف الحسابات صلاحية المدير العام فقط.', 403);
        }
        if ($user->id === $actor->id || $user->isSuperAdmin()) {
            throw new AdminActionException('لا يمكن حذف حساب المدير العام.', 403);
        }

        $snapshot = $user->only(['id', 'name', 'email', 'phone', 'role', 'wilaya']);
        try {
            DB::transaction(function () use ($user) {
                $user->tokens()->delete();
                $user->delete();
            });
        } catch (QueryException) {
            throw new AdminActionException('لا يمكن حذف هذا الحساب لأنه مرتبط بسجلات مالية أو دراسية. جمّده بدلاً من ذلك.');
        }

        $this->audit->log('user.deleted', null, $snapshot, [], $reason, 'users.delete', $actor);
    }

    private function guard(User $actor, User $user): void
    {
        if ($user->id === $actor->id) {
            throw new AdminActionException('لا يمكنك تنفيذ هذا الإجراء على حسابك.', 403);
        }
        if ($user->isSuperAdmin()) {
            throw new AdminActionException('لا يمكن تنفيذ هذا الإجراء على حساب المدير العام.', 403);
        }
        if ($user->isStaff() && ! $actor->isSuperAdmin()) {
            throw new AdminActionException('حسابات الموظفين يديرها المدير العام فقط.', 403);
        }
        $this->teachers->guardScope($actor, $user);
    }
}
