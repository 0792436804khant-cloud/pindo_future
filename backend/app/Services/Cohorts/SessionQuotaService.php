<?php

namespace App\Services\Cohorts;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Role;
use App\Models\User;
use Illuminate\Support\Facades\DB;

/**
 * Counts the sessions of a subscription. A student uses one session of the quota the first time
 * they enter a regular class; coming back to the same class is free. The server counts when it
 * hands out the entry token, so nothing depends on what the app reports. A class the student
 * missed is used up too, once it is over and the teacher did teach it (ClassSettlementService).
 */
class SessionQuotaService
{
    public function __construct(private readonly RenewalNoticeService $renewals) {}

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

            $this->renewals->sessionCounted($member);

            return true;
        });
    }

    /** The class was taught and this member did not come. True when it was written down. */
    public function countAbsence(ClassroomSession $session, int $memberId): bool
    {
        return DB::transaction(function () use ($session, $memberId) {
            $member = CohortMember::whereKey($memberId)->lockForUpdate()->first();
            $quota = (int) ($member?->sessions_quota ?? 8);
            if (! $member || ($quota > 0 && $member->sessions_attended >= $quota)) {
                return false; // the subscription did not cover this class
            }
            $written = DB::table('session_quota_uses')->insertOrIgnore([
                'cohort_id' => $session->cohort_id,
                'classroom_session_id' => $session->id,
                'student_id' => $member->student_id,
                'absent' => true,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            if ($written === 0) {
                return false;
            }
            // Without a limit there is nothing to use up; the absence is only remembered.
            if ($quota > 0) {
                $member->update([
                    'sessions_attended' => $member->sessions_attended + 1,
                    'sessions_absent' => $member->sessions_absent + 1,
                ]);
                $this->renewals->absenceCounted($member);
            }

            return true;
        });
    }

    /**
     * The teacher did not teach this class: whoever entered gets it back.
     *
     * @return list<int> their ids
     */
    public function giveBack(ClassroomSession $session): array
    {
        return DB::transaction(function () use ($session) {
            $uses = DB::table('session_quota_uses')->where('classroom_session_id', $session->id);
            $studentIds = (clone $uses)->where('absent', false)->pluck('student_id')->map(fn ($id) => (int) $id)->all();
            CohortMember::where('cohort_id', $session->cohort_id)->whereIn('student_id', $studentIds)
                ->where('sessions_attended', '>', 0)
                ->orderBy('id')->lockForUpdate()->get()
                ->each(fn (CohortMember $m) => $m->update(['sessions_attended' => $m->sessions_attended - 1]));
            $uses->delete();

            return $studentIds;
        });
    }
}
