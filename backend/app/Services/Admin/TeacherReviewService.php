<?php

namespace App\Services\Admin;

use App\Models\AppNotification;
use App\Models\Role;
use App\Models\User;
use App\Services\CacheManagerService;

/** Teacher verification (KYC) decisions and temporary teacher suspension. */
class TeacherReviewService
{
    public function __construct(
        private readonly AuditLogger $audit,
        private readonly StaffScopeService $scopes,
    ) {}

    public function findTeacher(int $id): User
    {
        return User::where('role', Role::TEACHER)->findOrFail($id);
    }

    public function approve(User $teacher, User $actor): User
    {
        $this->guardScope($actor, $teacher);
        $before = $teacher->only(['is_verified', 'verification_status', 'rejection_reason']);

        $teacher->update([
            'is_verified' => true,
            'verification_status' => 'verified',
            'verified_at' => now(),
            'rejection_reason' => null,
        ]);

        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'teacher_verified',
            'title' => '🎉 تهانينا! تم توثيق حسابك كأستاذ رسمي معتمد',
            'body' => 'قامت إدارة منصة بيندو فيوتشر بمراجعة شهاداتك واعتماد حسابك. شارة التوثيق الزرقاء مفعلة الآن ويمكنك إطلاق الأفواج والحصص المباشرة.',
        ]);

        $this->audit->log('teacher.approved', $teacher, $before, $teacher->only(array_keys($before)), permission: 'teachers.approve', actor: $actor);
        app(CacheManagerService::class)->invalidateTeacher($teacher->id);

        return $teacher;
    }

    public function reject(User $teacher, string $reason, User $actor): User
    {
        $this->guardScope($actor, $teacher);
        $reason = $this->requireReason($reason);
        $before = $teacher->only(['is_verified', 'verification_status', 'rejection_reason']);

        $teacher->update([
            'is_verified' => false,
            'verification_status' => 'rejected',
            'rejection_reason' => $reason,
        ]);

        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'teacher_verification_rejected',
            'title' => '⚠️ تنبيه من إدارة المنصة حول ملف التوثيق',
            'body' => "طلب التوثيق يحتاج إلى تصحيح للأسباب التالية: {$reason}. يرجى تحديث الوثائق المطلوبة لإعادة التفعيل الفوري.",
        ]);

        $this->audit->log('teacher.rejected', $teacher, $before, $teacher->only(array_keys($before)), $reason, 'teachers.approve', $actor);
        app(CacheManagerService::class)->invalidateTeacher($teacher->id);

        return $teacher;
    }

    public function guardScope(User $actor, User $user): void
    {
        if (! $this->scopes->allowsUser($actor, $user)) {
            throw new AdminActionException('هذا الحساب خارج نطاق صلاحياتك (الولاية أو المستوى).', 403);
        }
    }

    public static function requireReason(?string $reason, int $min = 5): string
    {
        $reason = trim((string) $reason);
        if (mb_strlen($reason) < $min) {
            throw new AdminActionException("يجب كتابة سبب واضح ({$min} أحرف على الأقل).");
        }

        return $reason;
    }
}
