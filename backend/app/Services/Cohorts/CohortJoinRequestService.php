<?php

namespace App\Services\Cohorts;

use App\Models\AppNotification;
use App\Models\CohortJoinRequest;
use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\CacheManagerService;
use App\Support\InstitutionAccess;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Facades\DB;

/** Entering a free cohort: the student asks, its teacher or institution answers. No payment. */
class CohortJoinRequestService
{
    /** A refused student may ask again after this long. */
    public const HOURS_BEFORE_ASKING_AGAIN = 24;

    /** Asking and withdrawing in a loop must not flood the teacher. */
    private const PER_DAY = 3;

    public function __construct(
        private readonly SubscriptionActivator $subscriptions,
        private readonly CacheManagerService $cache,
    ) {}

    public function ask(StudyCohort $cohort, User $student, string $package, ?string $message): CohortJoinRequest
    {
        return DB::transaction(function () use ($cohort, $student, $package, $message) {
            $cohort = StudyCohort::whereKey($cohort->id)->lockForUpdate()->firstOrFail();
            $this->assertOpen($cohort, $package);
            $member = $this->member($cohort, $student->id);
            if ($member && ! $this->subscriptions->bringsSomethingNew($member, $cohort->resolvePackagePricing($package))) {
                throw new AdminActionException('أنت مسجل بالفعل في هذا الفوج التعليمي');
            }
            if (! $member && $cohort->freePlacesLeft() === 0) {
                throw new AdminActionException('عذراً، هذا الفوج ممتلئ حالياً');
            }

            $mine = CohortJoinRequest::where('cohort_id', $cohort->id)->where('student_id', $student->id);
            $waiting = (clone $mine)->where('status', CohortJoinRequest::PENDING)->first();
            if ($waiting) {
                // Pressed twice, or a better introduction: still one request.
                $waiting->update(['package_type' => $package, 'message' => $message ?? $waiting->message]);

                return $waiting;
            }
            $refused = (clone $mine)->where('status', CohortJoinRequest::REJECTED)->whereNotNull('decided_by')
                ->where('decided_at', '>', now()->subHours(self::HOURS_BEFORE_ASKING_AGAIN))->exists();
            if ($refused) {
                throw new AdminActionException('لم يُقبل طلبك قبل قليل. يمكنك إرسال طلب جديد بعد يوم.');
            }

            if ((clone $mine)->where('created_at', '>', now()->subDay())->count() >= self::PER_DAY) {
                throw new AdminActionException('أرسلت عدة طلبات إلى هذا الفوج اليوم. حاول غداً.');
            }

            $request = CohortJoinRequest::create([
                'cohort_id' => $cohort->id, 'student_id' => $student->id, 'package_type' => $package, 'message' => $message,
                'status' => CohortJoinRequest::PENDING,
            ]);
            foreach (array_unique(array_filter([$cohort->teacher_id, $cohort->earningRecipientId()])) as $userId) {
                $this->tell($userId, 'cohort_join_requested', 'طلب دخول إلى فوجك المجاني',
                    "يطلب التلميذ {$student->name} الدخول إلى الفوج «{$cohort->name}». افتح طلبات الدخول لتقبله أو ترفضه.", $request);
            }
            $this->cache->invalidateTeacher($cohort->teacher_id);

            return $request;
        });
    }

    public function withdraw(StudyCohort $cohort, User $student): void
    {
        $changed = CohortJoinRequest::where('cohort_id', $cohort->id)->where('student_id', $student->id)
            ->where('status', CohortJoinRequest::PENDING)
            ->update(['status' => CohortJoinRequest::WITHDRAWN, 'decided_at' => now()]);
        if ($changed === 0) {
            throw new AdminActionException('لا يوجد طلب ينتظر الرد في هذا الفوج.', 404);
        }
        $this->cache->invalidateTeacher($cohort->teacher_id);
    }

    public function accept(CohortJoinRequest $request, User $actor): CohortMember
    {
        return DB::transaction(function () use ($request, $actor) {
            // Always the cohort first, then its request: the same order as ask().
            $cohort = StudyCohort::whereKey($request->cohort_id)->lockForUpdate()->firstOrFail();
            $request = $this->waiting($request);
            $this->assertOpen($cohort, $request->package_type);
            if (! $this->member($cohort, $request->student_id) && $cohort->freePlacesLeft() === 0) {
                throw new AdminActionException('الفوج ممتلئ. زد عدد المقاعد ثم اقبل الطلب.');
            }
            $member = $this->subscriptions->grantFree($cohort, $request->student_id, $request->package_type);
            $this->decide($request, CohortJoinRequest::ACCEPTED, $actor, null);
            $this->tell($request->student_id, 'cohort_join_accepted', 'قُبل طلبك: مرحباً بك في الفوج',
                "أنت الآن في الفوج «{$cohort->name}». تجده في «حصصي».", $request);
            $this->cache->invalidateTeacher($cohort->teacher_id);
            $this->cache->invalidateStudent($request->student_id);

            return $member;
        });
    }

    public function reject(CohortJoinRequest $request, User $actor, ?string $reason): void
    {
        DB::transaction(function () use ($request, $actor, $reason) {
            $cohort = StudyCohort::whereKey($request->cohort_id)->lockForUpdate()->firstOrFail();
            $request = $this->waiting($request);
            $this->decide($request, CohortJoinRequest::REJECTED, $actor, $reason);
            $this->tell($request->student_id, 'cohort_join_rejected', 'لم يُقبل طلب الدخول',
                "الفوج «{$cohort->name}»" . ($reason ? ": {$reason}" : ' لم يقبل طلبك هذه المرة.'), $request);
            $this->cache->invalidateTeacher($cohort->teacher_id);
        });
    }

    /** The teacher added the student directly: the open request is answered with it. */
    public function settle(StudyCohort $cohort, int $studentId, ?int $actorId): void
    {
        CohortJoinRequest::where('cohort_id', $cohort->id)->where('student_id', $studentId)
            ->where('status', CohortJoinRequest::PENDING)
            ->update(['status' => CohortJoinRequest::ACCEPTED, 'decided_by' => $actorId, 'decided_at' => now()]);
    }

    /** Requests waiting in the cohorts this person teaches or manages, oldest first. */
    public function waitingFor(User $user, ?int $cohortId = null): array
    {
        return $this->visibleTo($user)
            ->where('status', CohortJoinRequest::PENDING)
            ->when($cohortId, fn (Builder $q) => $q->where('cohort_id', $cohortId))
            ->with(['student:id,name,student_id,wilaya,academic_level,stream,created_at', 'cohort', 'cohort.institution:id,name'])
            ->oldest('id')->limit(300)->get()
            ->map(fn (CohortJoinRequest $r) => [
                'id' => $r->id,
                'cohort_id' => $r->cohort_id,
                'cohort_name' => $r->cohort?->name,
                'institution_name' => $r->cohort?->institution?->name,
                'free_places' => $r->cohort?->freePlacesLeft(),
                'package_type' => $r->package_type,
                'message' => $r->message,
                'requested_at' => $r->created_at->toIso8601String(),
                'student' => [
                    'id' => $r->student_id,
                    'name' => $r->student?->name ?? 'تلميذ',
                    'student_id' => $r->student?->student_id,
                    'wilaya' => $r->student?->wilaya,
                    'academic_level' => $r->student?->academic_level,
                    'stream' => $r->student?->stream,
                    'registered_at' => $r->student?->created_at?->toDateString(),
                ],
            ])->all();
    }

    /** The student's own requests; the last one of each cohort. */
    public function mine(User $student): array
    {
        return CohortJoinRequest::whereIn('id', CohortJoinRequest::where('student_id', $student->id)->selectRaw('max(id)')->groupBy('cohort_id'))
            ->with(['cohort:id,name,subject,teacher_id', 'cohort.teacher:id,name'])
            ->latest('id')->limit(50)->get()
            ->map(fn (CohortJoinRequest $r) => [
                'id' => $r->id,
                'cohort_id' => $r->cohort_id,
                'cohort_name' => $r->cohort?->name,
                'subject' => $r->cohort?->subject,
                'teacher_name' => $r->cohort?->teacher?->name,
                'package_type' => $r->package_type,
                'status' => $r->status,
                'reason' => $r->reason,
                'requested_at' => $r->created_at->toIso8601String(),
                'decided_at' => $r->decided_at?->toIso8601String(),
            ])->all();
    }

    private function visibleTo(User $user): Builder
    {
        $institutionIds = InstitutionAccess::managedInstitutionIds($user);

        return CohortJoinRequest::query()->whereHas('cohort', fn (Builder $q) => $q
            ->where('teacher_id', $user->id)
            ->when($institutionIds !== [], fn (Builder $q) => $q->orWhereIn('institution_id', $institutionIds)));
    }

    private function assertOpen(StudyCohort $cohort, string $package): void
    {
        if (! in_array($package, $cohort->freePackages(), true)) {
            throw new AdminActionException('هذا العرض لم يعد مجانياً.');
        }
        if (! $cohort->is_active || ! $cohort->freeEntryOpen()) {
            throw new AdminActionException('الفوج المجاني غير مفتوح حالياً: ينتظر موافقة الإدارة أو انتهت مدته.');
        }
        if ($cohort->belongsToInstitution() && ! $cohort->institution?->isApproved()) {
            throw new AdminActionException('المؤسسة صاحبة هذا الفوج غير متاحة حالياً.');
        }
    }

    private function member(StudyCohort $cohort, int $studentId): ?CohortMember
    {
        return CohortMember::where('cohort_id', $cohort->id)->where('student_id', $studentId)->where('status', 'active')->first();
    }

    private function waiting(CohortJoinRequest $request): CohortJoinRequest
    {
        $request = CohortJoinRequest::whereKey($request->id)->lockForUpdate()->firstOrFail();
        if ($request->status !== CohortJoinRequest::PENDING) {
            throw new AdminActionException($request->status === CohortJoinRequest::WITHDRAWN ? 'سحب التلميذ طلبه.' : 'تمت الإجابة على هذا الطلب من قبل.');
        }

        return $request;
    }

    private function decide(CohortJoinRequest $request, string $status, User $actor, ?string $reason): void
    {
        $request->update(['status' => $status, 'decided_by' => $actor->id, 'decided_at' => now(), 'reason' => $reason]);
    }

    private function tell(int $userId, string $type, string $title, string $body, CohortJoinRequest $request): void
    {
        AppNotification::create([
            'user_id' => $userId, 'type' => $type, 'title' => $title, 'body' => $body,
            'data' => [
                'cohort_id' => $request->cohort_id,
                'teacher_id' => $request->cohort?->teacher?->teacher_id,
                'join_request_id' => $request->id,
            ],
        ]);
    }
}
