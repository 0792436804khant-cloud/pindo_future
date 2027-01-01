<?php

namespace App\Services\Cohorts;

use App\Models\AppNotification;
use App\Models\CohortFreeAgreement;
use App\Models\CohortJoinRequest;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\AuditLogger;
use App\Services\CacheManagerService;
use App\Services\Teachers\TeacherFollowService;
use App\Services\Search\SearchIndex;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Opening something for free (price 0). Before students see it, the administration approves it, or
 * proposes terms (a limit of students, an end date, a text) that the teacher or the institution
 * accepts. The answers are kept in cohort_free_agreements; study_cohorts holds the current state.
 */
class FreeCohortService
{
    private const PERMISSION = 'cohorts.manage';

    public function __construct(
        private readonly AuditLogger $audit,
        private readonly CacheManagerService $cache,
    ) {}

    /** Called on every save of a cohort, so that no form or older app can open a free cohort alone. */
    public static function mark(StudyCohort $cohort): void
    {
        $free = $cohort->freePackages();
        if ($free === []) {
            $cohort->free_status = null;
        } elseif ($cohort->free_status === null || array_diff($free, $cohort->freePackages(original: true)) !== []) {
            $cohort->free_status = CohortFreeAgreement::PENDING;
        }
        if ($cohort->free_status === null || $cohort->free_status === CohortFreeAgreement::PENDING) {
            $cohort->free_max_students = null;
            $cohort->free_until = null;
        }
        if ($cohort->isFree()) {
            $cohort->extra_sessions_is_paid = false;
            $cohort->extra_session_price_dzd = 0;
        }
    }

    /** The other half of {@see mark()}, once the cohort is saved. */
    public function follow(StudyCohort $cohort): void
    {
        $statusChanged = $cohort->wasChanged('free_status') || ($cohort->wasRecentlyCreated && $cohort->free_status !== null);
        $offersChanged = $cohort->wasChanged(['sells_live', 'live_sessions_price', 'sells_library', 'library_price', 'sells_bundle', 'bundle_price']);
        if (! $statusChanged && ! ($offersChanged && $cohort->free_status === CohortFreeAgreement::PENDING)) {
            return;
        }

        DB::transaction(function () use ($cohort) {
            if ($cohort->free_status === null) {
                $this->agreements($cohort)->current()->update(['status' => CohortFreeAgreement::CLOSED]);
                $this->leaveFree($cohort);

                return;
            }
            if ($cohort->free_status !== CohortFreeAgreement::PENDING) {
                return;
            }
            $waiting = $this->agreements($cohort)->where('status', CohortFreeAgreement::PENDING)->first();
            if ($waiting) {
                $waiting->update(['packages' => $cohort->freePackages()]);
            } else {
                $this->open($cohort, auth()->id(), null);
            }
        });
    }

    /** The owner asks again: after a refusal, after the agreed end, or to answer the terms. */
    public function request(StudyCohort $cohort, User $owner, ?string $note): CohortFreeAgreement
    {
        return DB::transaction(function () use ($cohort, $owner, $note) {
            $cohort = $this->lock($cohort);
            if ($cohort->free_status === null) {
                throw new AdminActionException('هذا الفوج ليس مجانياً.');
            }
            if ($cohort->freeEntryOpen()) {
                throw new AdminActionException('الإدارة موافقة على هذا الفوج، وهو مفتوح.');
            }
            $waiting = $this->agreements($cohort)->where('status', CohortFreeAgreement::PENDING)->first();
            if ($waiting) {
                $waiting->update(['owner_note' => $note ?? $waiting->owner_note]);

                return $waiting;
            }
            $cohort->forceFill(['free_status' => CohortFreeAgreement::PENDING, 'free_max_students' => null, 'free_until' => null])->saveQuietly();

            return $this->open($cohort, $owner->id, $note);
        });
    }

    /** The owner agrees with the administration's terms: the cohort opens. */
    public function acceptTerms(StudyCohort $cohort, User $owner): CohortFreeAgreement
    {
        return DB::transaction(function () use ($cohort, $owner) {
            $cohort = $this->lock($cohort);
            $agreement = $this->agreements($cohort)->where('status', CohortFreeAgreement::TERMS)->latest('id')->first()
                ?? throw new AdminActionException('لا توجد شروط تنتظر قبولك.');
            $agreement->update(['accepted_by' => $owner->id, 'accepted_at' => now()]);
            $this->openCohort($cohort, $agreement);
            $this->tellAdministration('cohort_free_terms_accepted', 'قُبلت شروط الفوج المجاني',
                "قبل {$owner->name} شروط الفوج «{$cohort->name}»، وهو مفتوح الآن.", $cohort);

            return $agreement;
        });
    }

    public function approve(StudyCohort $cohort, User $actor): void
    {
        DB::transaction(function () use ($cohort, $actor) {
            [$cohort, $agreement] = $this->waiting($cohort);
            $agreement->update(['reviewed_by' => $actor->id, 'reviewed_at' => now(), 'terms' => null, 'max_students' => null, 'until' => null]);
            $this->openCohort($cohort, $agreement);
            $this->tellOwner($cohort, 'cohort_free_approved', 'وافقت الإدارة على فوجك المجاني',
                "الفوج «{$cohort->name}» مفتوح الآن. يرسل التلاميذ طلبات الدخول وأنت تقبلها.");
            $this->audit->log('cohort.free_approved', $cohort, [], ['packages' => $agreement->packages], null, self::PERMISSION, $actor);
        });
    }

    /** @param array{terms?: ?string, max_students?: mixed, until?: mixed} $terms */
    public function proposeTerms(StudyCohort $cohort, array $terms, User $actor): void
    {
        $text = trim((string) ($terms['terms'] ?? '')) ?: null;
        $max = ! empty($terms['max_students']) ? (int) $terms['max_students'] : null;
        $until = ! empty($terms['until']) ? Carbon::parse($terms['until'])->startOfDay() : null;
        if ($text === null && $max === null && $until === null) {
            throw new AdminActionException('اكتب شرطاً واحداً على الأقل، أو اختر «موافقة».');
        }
        if ($until?->isBefore(today()->addDay())) {
            throw new AdminActionException('تاريخ نهاية المجانية يجب أن يكون في المستقبل.');
        }

        DB::transaction(function () use ($cohort, $text, $max, $until, $actor) {
            [$cohort, $agreement] = $this->waiting($cohort);
            $agreement->update([
                'status' => CohortFreeAgreement::TERMS, 'terms' => $text, 'max_students' => $max, 'until' => $until,
                'reviewed_by' => $actor->id, 'reviewed_at' => now(),
            ]);
            $cohort->forceFill(['free_status' => CohortFreeAgreement::TERMS])->saveQuietly();
            $this->changed($cohort);
            $this->tellOwner($cohort, 'cohort_free_terms', 'شروط الإدارة على فوجك المجاني',
                "الفوج «{$cohort->name}»: {$agreement->conditions()}. افتح الفوج واقبل الشروط ليُفتح للتلاميذ.");
            $this->audit->log('cohort.free_terms', $cohort, [], ['terms' => $agreement->conditions()], null, self::PERMISSION, $actor);
        });
    }

    /** Refuses a waiting cohort, or stops one that was open. Its students stay; nobody new enters. */
    public function reject(StudyCohort $cohort, string $reason, User $actor): void
    {
        $reason = trim($reason);
        if (mb_strlen($reason) < 5) {
            throw new AdminActionException('اكتب السبب ليفهمه صاحب الفوج.');
        }
        DB::transaction(function () use ($cohort, $reason, $actor) {
            $cohort = $this->lock($cohort);
            if ($cohort->free_status === null || $cohort->free_status === CohortFreeAgreement::REJECTED) {
                throw new AdminActionException('لا يوجد طلب مجاني في هذا الفوج.');
            }
            $this->agreements($cohort)->current()->latest('id')->first()?->update([
                'status' => CohortFreeAgreement::REJECTED, 'review_note' => $reason, 'reviewed_by' => $actor->id, 'reviewed_at' => now(),
            ]);
            $before = $cohort->free_status;
            $cohort->forceFill(['free_status' => CohortFreeAgreement::REJECTED])->saveQuietly();
            $this->changed($cohort);
            $this->tellOwner($cohort, 'cohort_free_rejected', 'لم توافق الإدارة على الفوج المجاني',
                "الفوج «{$cohort->name}»: {$reason}. يمكنك وضع سعر له، أو إرسال الطلب من جديد مع توضيح.");
            $this->audit->log('cohort.free_rejected', $cohort, ['free_status' => $before], ['free_status' => CohortFreeAgreement::REJECTED], $reason, self::PERMISSION, $actor);
        });
    }

    /** What the owner sees about the free state of a cohort; null when nothing is free. */
    public function state(StudyCohort $cohort): ?array
    {
        if ($cohort->free_status === null) {
            return null;
        }
        $agreement = $cohort->relationLoaded('freeAgreement') ? $cohort->freeAgreement : $cohort->freeAgreement()->first();
        $ended = $cohort->free_status === CohortFreeAgreement::APPROVED && ! $cohort->freeEntryOpen();

        return [
            'status' => $ended ? 'ended' : $cohort->free_status,
            'label' => $ended ? 'انتهت مدة المجانية' : CohortFreeAgreement::LABELS[$cohort->free_status],
            'conditions' => $agreement?->conditions(),
            'terms' => $agreement?->terms,
            'max_students' => $agreement?->max_students,
            'until' => $agreement?->until?->format('Y-m-d'),
            'review_note' => $agreement?->review_note,
            'owner_note' => $agreement?->owner_note,
        ];
    }

    private function open(StudyCohort $cohort, ?int $ownerId, ?string $note): CohortFreeAgreement
    {
        $this->agreements($cohort)->current()->update(['status' => CohortFreeAgreement::CLOSED]);
        $agreement = CohortFreeAgreement::create([
            'cohort_id' => $cohort->id,
            'requested_by' => $ownerId ?? $cohort->teacher_id,
            'status' => CohortFreeAgreement::PENDING,
            'packages' => $cohort->freePackages(),
            'owner_note' => $note,
        ]);
        $by = $cohort->institution?->name ?? $cohort->teacher?->name;
        $this->tellAdministration('cohort_free_review_requested', 'فوج مجاني بانتظار الموافقة',
            "«{$cohort->name}» ({$by}). راجعه من مركز التحكم ← الأفواج.", $cohort);
        $this->changed($cohort);

        return $agreement;
    }

    private function openCohort(StudyCohort $cohort, CohortFreeAgreement $agreement): void
    {
        $agreement->update(['status' => CohortFreeAgreement::APPROVED, 'review_note' => null]);
        $cohort->forceFill([
            'free_status' => CohortFreeAgreement::APPROVED,
            'free_max_students' => $agreement->max_students,
            'free_until' => $agreement->until,
        ])->saveQuietly();
        // Students who were inside before follow the same date, also those stopped by the old one.
        $until = $agreement->until?->copy()->endOfDay();
        $this->freeMembers($cohort)->update(['ends_at' => $until]);
        $this->freeMembers($cohort, 'suspended')->whereBetween('ends_at', [now()->subDays(60), now()])->update(['status' => 'active', 'ends_at' => $until]);
        $cohort->recalculateEnrolledCount();
        $this->changed($cohort);
        TeacherFollowService::announceWhenSaved($cohort);
    }

    /** The cohort now has a price: open requests are answered, and free students get a last month. */
    private function leaveFree(StudyCohort $cohort): void
    {
        $requests = CohortJoinRequest::where('cohort_id', $cohort->id)->where('status', CohortJoinRequest::PENDING)->get();
        foreach ($requests as $request) {
            $request->update(['status' => CohortJoinRequest::REJECTED, 'reason' => 'أصبح الفوج مدفوعاً.', 'decided_at' => now()]);
            $this->tell($request->student_id, 'cohort_join_rejected', 'لم يعد الفوج مجانياً',
                "أصبح الفوج «{$cohort->name}» مدفوعاً. افتحه لترى العروض.", $cohort);
        }

        $endsAt = now()->addDays(SubscriptionActivator::DAYS);
        foreach ($this->freeMembers($cohort)->whereNull('ends_at')->get() as $member) {
            $member->update(['ends_at' => $endsAt, 'sessions_quota' => (int) $member->sessions_attended + $cohort->sessionsPerCycle()]);
            $this->tell($member->student_id, 'cohort_no_longer_free', 'الفوج لم يعد مجانياً',
                "أصبح الفوج «{$cohort->name}» مدفوعاً. دخولك يبقى مفتوحاً مجاناً إلى غاية {$endsAt->format('Y-m-d')}، ثم تختار عرضاً إن أردت البقاء.", $cohort);
            $this->cache->invalidateStudent($member->student_id);
        }
    }

    /** Students who entered without paying: no limit of classes. */
    private function freeMembers(StudyCohort $cohort, string $status = 'active'): Builder
    {
        return CohortMember::where('cohort_id', $cohort->id)->where('status', $status)
            ->where('sessions_quota', 0)->where('price_paid_dzd', '<=', 0);
    }

    /** @return array{0: StudyCohort, 1: CohortFreeAgreement} */
    private function waiting(StudyCohort $cohort): array
    {
        $cohort = $this->lock($cohort);
        if (! in_array($cohort->free_status, [CohortFreeAgreement::PENDING, CohortFreeAgreement::TERMS, CohortFreeAgreement::REJECTED], true)) {
            throw new AdminActionException('لا يوجد طلب ينتظر القرار في هذا الفوج.');
        }
        $agreement = $this->agreements($cohort)->current()->latest('id')->first()
            ?? CohortFreeAgreement::create(['cohort_id' => $cohort->id, 'requested_by' => $cohort->teacher_id, 'status' => CohortFreeAgreement::PENDING, 'packages' => $cohort->freePackages()]);

        return [$cohort, $agreement];
    }

    private function lock(StudyCohort $cohort): StudyCohort
    {
        return StudyCohort::whereKey($cohort->id)->lockForUpdate()->firstOrFail();
    }

    private function agreements(StudyCohort $cohort): Builder
    {
        return CohortFreeAgreement::where('cohort_id', $cohort->id);
    }

    /** saveQuietly() skips the model events, so what depends on them is refreshed here. */
    private function changed(StudyCohort $cohort): void
    {
        SearchIndex::forget();
        $this->cache->invalidateTeacher($cohort->teacher_id);
    }

    private function tellOwner(StudyCohort $cohort, string $type, string $title, string $body): void
    {
        // The institution decides for its cohorts; its teacher is told too.
        foreach (array_unique(array_filter([$cohort->earningRecipientId(), $cohort->teacher_id])) as $userId) {
            $this->tell($userId, $type, $title, $body, $cohort);
        }
    }

    private function tellAdministration(string $type, string $title, string $body, StudyCohort $cohort): void
    {
        User::where('role', Role::ADMIN)->pluck('id')->each(fn (int $id) => $this->tell($id, $type, $title, $body, $cohort));
    }

    private function tell(int $userId, string $type, string $title, string $body, StudyCohort $cohort): void
    {
        AppNotification::create(['user_id' => $userId, 'type' => $type, 'title' => $title, 'body' => $body,
            'data' => ['cohort_id' => $cohort->id, 'teacher_id' => $cohort->teacher?->teacher_id]]);
    }
}
