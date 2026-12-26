<?php

namespace App\Services\Cohorts;

use App\Models\AppNotification;
use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Counts the sessions of a subscription. A student uses one session of the quota the first time
 * they enter a regular class; coming back to the same class is free. The server counts when it
 * hands out the entry token, so nothing depends on what the app reports.
 */
class SessionQuotaService
{
    /** Only regular classes of a cohort use the quota; extra ones have their own rules. */
    public function appliesTo(ClassroomSession $session, User $user): bool
    {
        return $session->cohort_id !== null
            && $user->role === Role::STUDENT
            && ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR) === ClassroomSession::CATEGORY_REGULAR;
    }

    /** This class was already counted for this student. */
    public function hasEntered(ClassroomSession $session, int $studentId): bool
    {
        return DB::table('session_quota_uses')
            ->where('classroom_session_id', $session->id)
            ->where('student_id', $studentId)
            ->exists();
    }

    /** False when the subscription does not cover this class (none, ended, no live, quota used). */
    public function enter(ClassroomSession $session, User $student): bool
    {
        return DB::transaction(function () use ($session, $student) {
            $member = CohortMember::where('cohort_id', $session->cohort_id)
                ->where('student_id', $student->id)
                ->where('status', 'active')
                ->lockForUpdate()
                ->first();
            if (! $member) {
                return false;
            }
            if ($this->hasEntered($session, $student->id)) {
                return true;
            }

            $quota = (int) ($member->sessions_quota ?? 8);
            $attended = (int) ($member->sessions_attended ?? 0);
            if ($member->hasEnded() || ! $member->live_access || ($quota > 0 && $attended >= $quota)) {
                return false;
            }

            DB::table('session_quota_uses')->insert([
                'cohort_id' => $session->cohort_id,
                'classroom_session_id' => $session->id,
                'student_id' => $student->id,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            $member->update(['sessions_attended' => ++$attended]);

            if ($quota > 0 && $attended >= $quota) {
                AppNotification::create([
                    'user_id' => $student->id,
                    'type' => 'subscription_quota_reached',
                    'title' => 'وصلت إلى الحصة الأخيرة في اشتراكك',
                    'body' => "هذه هي الحصة الأخيرة ({$attended}/{$quota}) ضمن دورتك الحالية. يرجى تجديد اشتراكك قبل الحصة القادمة.",
                    'data' => [
                        'cohort_id' => $session->cohort_id,
                        'sessions_attended' => $attended,
                        'sessions_quota' => $quota,
                    ],
                ]);
            }

            return true;
        });
    }
}
