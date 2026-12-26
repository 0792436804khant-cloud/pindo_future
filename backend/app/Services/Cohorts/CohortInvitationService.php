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
    public function __construct(private readonly CacheManagerService $cache) {}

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

            $quota = max(1, (int) ($cohort->included_sessions_count ?? 8));
            // Enters at once with whatever is free here; anything paid needs a receipt.
            $freeLive = in_array(0.0, [$cohort->priceOf(StudyCohort::PACKAGE_LIVE_ONLY), $cohort->priceOf(StudyCohort::PACKAGE_FULL_BUNDLE)], true);
            $freeLibrary = in_array(0.0, [$cohort->priceOf(StudyCohort::PACKAGE_LIBRARY_ONLY), $cohort->priceOf(StudyCohort::PACKAGE_FULL_BUNDLE)], true);
            $free = $freeLive || $freeLibrary;
            $member->fill([
                'status' => $free ? 'active' : 'pending',
                'package_type' => match (true) {
                    $freeLive && ! $freeLibrary => StudyCohort::PACKAGE_LIVE_ONLY,
                    $freeLibrary && ! $freeLive => StudyCohort::PACKAGE_LIBRARY_ONLY,
                    default => StudyCohort::PACKAGE_FULL_BUNDLE,
                },
                'live_access' => $freeLive,
                'library_access' => $freeLibrary,
                'sessions_quota' => $quota,
                'sessions_attended' => 0,
                'first_session_number' => 1,
                'last_session_number' => $quota,
                'joined_at' => $member->joined_at ?? now(),
                'ends_at' => null,
            ])->save();
            $cohort->recalculateEnrolledCount();

            AppNotification::create([
                'user_id' => $student->id,
                'type' => $free ? 'cohort_added' : 'cohort_invitation',
                'title' => $free ? 'أضافك أستاذ إلى فوجه' : 'دعوة للانضمام إلى فوج',
                'body' => $free
                    ? "أضافك الأستاذ {$cohort->teacher?->name} إلى فوج «{$cohort->name}». تجده في «حصصي»."
                    : "يدعوك الأستاذ {$cohort->teacher?->name} إلى فوج «{$cohort->name}». افتح الفوج واختر باقتك وأرسل وصل الدفع لتدخل.",
                'data' => ['cohort_id' => $cohort->id],
            ]);

            return $member;
        });

        $this->cache->invalidateTeacher($cohort->teacher_id);
        $this->cache->invalidateStudent($student->id);

        return $member;
    }
}
