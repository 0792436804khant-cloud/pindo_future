<?php

namespace App\Services\Institutions;

use App\Models\AppNotification;
use App\Models\Institution;
use App\Models\InstitutionMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Support\InstitutionAccess;
use Illuminate\Support\Facades\DB;

/**
 * Teachers joining an institution: the owner or a manager invites a teacher (by email or teacher
 * code), the teacher accepts or declines, and either side can end the membership. A teacher may
 * belong to several institutions and keeps their own cohorts and school support.
 */
class InstitutionMembershipService
{
    public function invite(Institution $institution, User $actor, string $identifier, string $role = InstitutionMember::ROLE_TEACHER): InstitutionMember
    {
        if ($role === InstitutionMember::ROLE_MANAGER && ! InstitutionAccess::isOwner($actor, $institution)) {
            throw new InstitutionException('تعيين المديرين من صلاحيات مالك المؤسسة فقط.', 403);
        }

        $identifier = trim($identifier);
        $teacher = User::where('role', Role::TEACHER)
            ->where(fn ($q) => $q->whereRaw('LOWER(email) = ?', [mb_strtolower($identifier)])->orWhere('teacher_id', $identifier))
            ->first();
        if (! $teacher) {
            throw new InstitutionException('لم نجد أستاذاً بهذا البريد أو الرمز. يجب أن يكون له حساب أستاذ على المنصة.', 404);
        }

        $member = DB::transaction(function () use ($institution, $actor, $teacher, $role) {
            $member = InstitutionMember::where('institution_id', $institution->id)
                ->where('user_id', $teacher->id)
                ->lockForUpdate()
                ->first();

            if ($member?->status === InstitutionMember::STATUS_ACTIVE) {
                throw new InstitutionException('هذا الأستاذ يعمل مع المؤسسة بالفعل.');
            }
            if ($member?->status === InstitutionMember::STATUS_INVITED) {
                throw new InstitutionException('أُرسلت دعوة لهذا الأستاذ وهي بانتظار رده.');
            }

            $member ??= new InstitutionMember(['institution_id' => $institution->id, 'user_id' => $teacher->id]);
            $member->fill([
                'role' => $role,
                'status' => InstitutionMember::STATUS_INVITED,
                'invited_by' => $actor->id,
                'invited_at' => now(),
                'joined_at' => null,
                'ended_at' => null,
            ])->save();

            return $member;
        });

        $roleLabel = $role === InstitutionMember::ROLE_MANAGER ? 'مديراً' : 'أستاذاً';
        AppNotification::create([
            'user_id' => $teacher->id,
            'type' => 'institution_invitation',
            'title' => "دعوة من {$institution->name}",
            'body' => "تدعوك «{$institution->name}» للانضمام إليها {$roleLabel}. اقبل الدعوة أو ارفضها من لوحتك ← مؤسساتي.",
            'data' => ['institution_id' => $institution->id, 'membership_id' => $member->id],
        ]);

        return $member->load('user:id,name,email,teacher_id');
    }

    public function accept(InstitutionMember $member, User $teacher): InstitutionMember
    {
        $this->assertInvitationFor($member, $teacher);
        if (! $member->institution->isApproved()) {
            throw new InstitutionException('هذه المؤسسة غير متاحة حالياً.');
        }

        $member->update(['status' => InstitutionMember::STATUS_ACTIVE, 'joined_at' => now()]);
        $this->notifyInstitution($member, 'institution_member_joined', "انضم {$teacher->name} إلى المؤسسة", "قبل {$teacher->name} دعوتكم ويمكنكم الآن إسناد أفواج إليه.");

        return $member;
    }

    public function decline(InstitutionMember $member, User $teacher): InstitutionMember
    {
        $this->assertInvitationFor($member, $teacher);

        $member->update(['status' => InstitutionMember::STATUS_DECLINED, 'ended_at' => now()]);
        $this->notifyInstitution($member, 'institution_invitation_declined', "اعتذر {$teacher->name} عن الدعوة", "رفض {$teacher->name} الانضمام إلى المؤسسة.");

        return $member;
    }

    /** The teacher leaves. Their institution cohorts must be given to another teacher first. */
    public function leave(InstitutionMember $member, User $teacher): InstitutionMember
    {
        if ($member->user_id !== $teacher->id || ! $member->isActive()) {
            throw new InstitutionException('لست عضواً نشطاً في هذه المؤسسة.', 403);
        }
        $this->assertNoActiveCohorts($member, 'لديك أفواج نشطة لهذه المؤسسة. اطلب منها إسنادها لأستاذ آخر قبل المغادرة.');

        $member->update(['status' => InstitutionMember::STATUS_LEFT, 'ended_at' => now()]);
        $this->notifyInstitution($member, 'institution_member_left', "غادر {$teacher->name} المؤسسة", "أنهى {$teacher->name} عمله مع المؤسسة.");

        return $member;
    }

    /** The owner or a manager ends a membership or withdraws an invitation. A manager cannot remove a manager. */
    public function remove(InstitutionMember $member, User $actor): InstitutionMember
    {
        $institution = $member->institution;
        if ($member->role === InstitutionMember::ROLE_MANAGER && ! InstitutionAccess::isOwner($actor, $institution)) {
            throw new InstitutionException('إزالة المديرين من صلاحيات مالك المؤسسة فقط.', 403);
        }
        if (! in_array($member->status, [InstitutionMember::STATUS_ACTIVE, InstitutionMember::STATUS_INVITED], true)) {
            throw new InstitutionException('هذا الأستاذ ليس عضواً في المؤسسة.');
        }
        $this->assertNoActiveCohorts($member, 'لهذا الأستاذ أفواج نشطة في المؤسسة. أسندها لأستاذ آخر أو أوقفها أولاً.');

        $wasActive = $member->isActive();
        $member->update(['status' => InstitutionMember::STATUS_REMOVED, 'ended_at' => now()]);

        if ($wasActive) {
            AppNotification::create([
                'user_id' => $member->user_id,
                'type' => 'institution_membership_ended',
                'title' => "انتهى عملك مع {$institution->name}",
                'body' => "أنهت «{$institution->name}» عضويتك فيها. أفواجك الخاصة لم تتأثر.",
                'data' => ['institution_id' => $institution->id],
            ]);
        }

        return $member;
    }

    public function changeRole(InstitutionMember $member, string $role): InstitutionMember
    {
        if (! $member->isActive()) {
            throw new InstitutionException('يمكن تغيير دور الأعضاء النشطين فقط.');
        }
        $member->update(['role' => $role]);

        return $member;
    }

    /** @return array<int, array<string, mixed>> */
    public function list(Institution $institution): array
    {
        return InstitutionMember::where('institution_id', $institution->id)
            ->whereIn('status', [InstitutionMember::STATUS_ACTIVE, InstitutionMember::STATUS_INVITED])
            ->with('user:id,name,email,teacher_id,teaching_subjects,is_verified')
            ->orderByRaw("CASE WHEN status = 'active' THEN 0 ELSE 1 END")
            ->orderBy('id')
            ->get()
            ->map(fn (InstitutionMember $m) => $this->presentForInstitution($m))
            ->all();
    }

    public function presentForInstitution(InstitutionMember $member): array
    {
        $member->loadMissing('user:id,name,email,teacher_id,teaching_subjects,is_verified');

        return [
            'id' => $member->id,
            'role' => $member->role,
            'status' => $member->status,
            'invited_at' => $member->invited_at?->toIso8601String(),
            'joined_at' => $member->joined_at?->toIso8601String(),
            'active_cohorts' => StudyCohort::where('institution_id', $member->institution_id)
                ->where('teacher_id', $member->user_id)->where('is_active', true)->count(),
            'teacher' => [
                'id' => $member->user?->id,
                'name' => $member->user?->name,
                'email' => $member->user?->email,
                'teacher_id' => $member->user?->teacher_id,
                'subjects' => $member->user?->teaching_subjects ?? [],
                'is_verified' => (bool) $member->user?->is_verified,
            ],
        ];
    }

    /** The teacher's side: invitations and institutions they work with. */
    public function forTeacher(User $teacher): array
    {
        $service = app(InstitutionService::class);

        return InstitutionMember::where('user_id', $teacher->id)
            ->whereIn('status', [InstitutionMember::STATUS_ACTIVE, InstitutionMember::STATUS_INVITED])
            ->with('institution')
            ->orderByRaw("CASE WHEN status = 'invited' THEN 0 ELSE 1 END")
            ->orderByDesc('id')
            ->get()
            ->filter(fn (InstitutionMember $m) => $m->institution !== null)
            ->map(fn (InstitutionMember $m) => [
                'id' => $m->id,
                'role' => $m->role,
                'status' => $m->status,
                'invited_at' => $m->invited_at?->toIso8601String(),
                'joined_at' => $m->joined_at?->toIso8601String(),
                'active_cohorts' => StudyCohort::where('institution_id', $m->institution_id)
                    ->where('teacher_id', $teacher->id)->where('is_active', true)->count(),
                'institution' => $service->publicSummary($m->institution),
            ])
            ->values()
            ->all();
    }

    private function assertInvitationFor(InstitutionMember $member, User $teacher): void
    {
        if ($member->user_id !== $teacher->id) {
            throw new InstitutionException('هذه الدعوة ليست لك.', 403);
        }
        if ($member->status !== InstitutionMember::STATUS_INVITED) {
            throw new InstitutionException('لم تعد هذه الدعوة قائمة.');
        }
    }

    private function assertNoActiveCohorts(InstitutionMember $member, string $message): void
    {
        $active = StudyCohort::where('institution_id', $member->institution_id)
            ->where('teacher_id', $member->user_id)
            ->where('is_active', true)
            ->exists();
        if ($active) {
            throw new InstitutionException($message);
        }
    }

    /** The owner and the managers hear about membership changes. */
    private function notifyInstitution(InstitutionMember $member, string $type, string $title, string $body): void
    {
        $institution = $member->institution;
        $recipients = InstitutionMember::where('institution_id', $institution->id)
            ->active()
            ->where('role', InstitutionMember::ROLE_MANAGER)
            ->where('user_id', '!=', $member->user_id)
            ->pluck('user_id')
            ->push($institution->owner_id)
            ->unique();

        foreach ($recipients as $userId) {
            AppNotification::create([
                'user_id' => $userId,
                'type' => $type,
                'title' => $title,
                'body' => $body,
                'data' => ['institution_id' => $institution->id, 'membership_id' => $member->id],
            ]);
        }
    }
}
