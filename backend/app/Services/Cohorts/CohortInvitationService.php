<?php

namespace App\Services\Cohorts;

use App\Models\AppNotification;
use App\Models\CohortMember;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\CacheManagerService;
use Illuminate\Support\Facades\DB;

/** A teacher adds a student to a cohort: direct entry when it is free, an invitation when it is paid. */
class CohortInvitationService
{
    public function __construct(
        private readonly CacheManagerService $cache,
        private readonly SubscriptionActivator $subscriptions,
        private readonly CohortJoinRequestService $requests,
    ) {}

    public function add(StudyCohort $cohort, User $student): CohortMember
    {
        $member = DB::transaction(function () use ($cohort, $student) {
            $cohort = StudyCohort::whereKey($cohort->id)->lockForUpdate()->firstOrFail();
            $member = CohortMember::firstOrNew(['cohort_id' => $cohort->id, 'student_id' => $student->id]);
            if ($member->exists && $member->status === 'active') {
                throw new AdminActionException('التلميذ مسجل بالفعل في هذا الفوج');
            }
            if ($member->exists && $member->status === 'pending') {
                throw new AdminActionException('التلميذ مدعو إلى هذا الفوج من قبل، وينتظر دفع الاشتراك أو مراجعة وصله.');
            }
            if ($cohort->isFull()) {
                throw new AdminActionException('الفوج ممتلئ، لقد تم الوصول إلى الحد الأقصى لعدد التلاميذ');
            }

            // Enters at once with whatever is free here and agreed with the administration; anything
            // paid needs a receipt.
            if ($cohort->isFree() && ! $cohort->freeEntryOpen()) {
                throw new AdminActionException('هذا الفوج مجاني وينتظر موافقة الإدارة. تضيف التلاميذ بعد الموافقة.');
            }
            $freePackages = $cohort->freeEntryOpen() ? $cohort->freePackages() : [];
            $free = $freePackages !== [];
            if ($free) {
                if ($cohort->freePlacesLeft() === 0) {
                    throw new AdminActionException("اكتمل عدد التلاميذ المتفق عليه مع الإدارة ({$cohort->free_max_students}).");
                }
                $live = array_diff($freePackages, [StudyCohort::PACKAGE_LIBRARY_ONLY]) !== [];
                $library = array_diff($freePackages, [StudyCohort::PACKAGE_LIVE_ONLY]) !== [];
                $member = $this->subscriptions->grantFree($cohort, $student->id, match (true) {
                    $live && $library => StudyCohort::PACKAGE_FULL_BUNDLE,
                    $live => StudyCohort::PACKAGE_LIVE_ONLY,
                    default => StudyCohort::PACKAGE_LIBRARY_ONLY,
                });
                $this->requests->settle($cohort, $student->id, $cohort->teacher_id);
            } else {
                $quota = $cohort->sessionsPerCycle();
                $member->fill([
                    'status' => 'pending',
                    'package_type' => StudyCohort::PACKAGE_FULL_BUNDLE,
                    'live_access' => false,
                    'library_access' => false,
                    'sessions_quota' => $quota,
                    'sessions_attended' => 0,
                    'first_session_number' => 1,
                    'last_session_number' => $quota,
                    'joined_at' => $member->joined_at ?? now(),
                    'ends_at' => null,
                ])->save();
            }

            AppNotification::create([
                'user_id' => $student->id,
                'type' => $free ? 'cohort_added' : 'cohort_invitation',
                'title' => $free ? 'أضافك أستاذ إلى فوجه' : 'دعوة للانضمام إلى فوج',
                'body' => $free
                    ? "أضافك الأستاذ {$cohort->teacher?->name} إلى فوج «{$cohort->name}». تجده في «حصصي»."
                    : "يدعوك الأستاذ {$cohort->teacher?->name} إلى فوج «{$cohort->name}». افتح الفوج واختر باقتك وأرسل وصل الدفع لتدخل.",
                'data' => ['cohort_id' => $cohort->id, 'teacher_id' => $cohort->teacher?->teacher_id],
            ]);

            return $member;
        });

        $this->cache->invalidateTeacher($cohort->teacher_id);
        $this->cache->invalidateStudent($student->id);

        return $member;
    }
}
