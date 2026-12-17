<?php

namespace App\Services\Admin;

use App\Models\AppNotification;
use App\Models\Institution;
use App\Models\User;

/** Administration decisions on language schools and academies, from the owner's ID card. */
class InstitutionReviewService
{
    public function __construct(private readonly AuditLogger $audit) {}

    public function approve(Institution $institution, User $actor): Institution
    {
        if ($institution->status === Institution::STATUS_APPROVED) {
            throw new AdminActionException('المؤسسة مقبولة بالفعل.');
        }
        if ($institution->status === Institution::STATUS_SUSPENDED) {
            throw new AdminActionException('المؤسسة معلّقة: استعمل «رفع التعليق».');
        }
        if (! $institution->id_document_path) {
            throw new AdminActionException('لم ترفع المؤسسة بطاقة هوية مالكها بعد.');
        }

        return $this->decide($institution, Institution::STATUS_APPROVED, null, $actor, 'institution.approved', 'institutions.approve',
            '🎉 تم قبول مؤسستك',
            "قبلت الإدارة «{$institution->name}». يمكنك الآن دعوة الأساتذة وفتح الأفواج.");
    }

    public function reject(Institution $institution, string $reason, User $actor): Institution
    {
        if (! in_array($institution->status, [Institution::STATUS_PENDING, Institution::STATUS_REJECTED], true)) {
            throw new AdminActionException('يمكن رفض المؤسسات التي تنتظر المراجعة فقط.');
        }
        $reason = TeacherReviewService::requireReason($reason);

        return $this->decide($institution, Institution::STATUS_REJECTED, $reason, $actor, 'institution.rejected', 'institutions.approve',
            'ملف مؤسستك يحتاج تصحيحاً',
            "لم تُقبل «{$institution->name}» بعد: {$reason}. أرسل بطاقة هوية جديدة من لوحة المؤسسة لإعادة المراجعة.");
    }

    public function suspend(Institution $institution, string $reason, User $actor): Institution
    {
        if ($institution->status !== Institution::STATUS_APPROVED) {
            throw new AdminActionException('يمكن تعليق المؤسسات المقبولة فقط.');
        }
        $reason = TeacherReviewService::requireReason($reason);

        return $this->decide($institution, Institution::STATUS_SUSPENDED, $reason, $actor, 'institution.suspended', 'institutions.suspend',
            'تم تعليق مؤسستك',
            "علّقت الإدارة «{$institution->name}»: {$reason}. لا يمكن إدارة الأساتذة والأفواج والسحب حتى رفع التعليق.");
    }

    public function reinstate(Institution $institution, User $actor): Institution
    {
        if ($institution->status !== Institution::STATUS_SUSPENDED) {
            throw new AdminActionException('المؤسسة ليست معلّقة.');
        }

        return $this->decide($institution, Institution::STATUS_APPROVED, null, $actor, 'institution.reinstated', 'institutions.suspend',
            'رُفع التعليق عن مؤسستك',
            "عادت «{$institution->name}» للعمل بشكل عادي.");
    }

    private function decide(Institution $institution, string $status, ?string $note, User $actor, string $action, string $permission, string $title, string $body): Institution
    {
        $before = $institution->only(['status', 'review_note']);

        $institution->update([
            'status' => $status,
            'review_note' => $note,
            'reviewed_by' => $actor->id,
            'reviewed_at' => now(),
        ]);

        AppNotification::create([
            'user_id' => $institution->owner_id,
            'type' => $action,
            'title' => $title,
            'body' => $body,
            'data' => ['institution_id' => $institution->id],
        ]);

        $this->audit->log($action, $institution, $before, $institution->only(array_keys($before)), $note, $permission, $actor);

        return $institution;
    }
}
