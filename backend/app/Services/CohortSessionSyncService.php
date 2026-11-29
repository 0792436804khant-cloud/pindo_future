<?php

namespace App\Services;

use App\Models\ClassroomSession;
use App\Models\CohortAttendanceSession;
use App\Models\StudyCohort;

class CohortSessionSyncService
{
    /**
     * Synchronize all non-cancelled ClassroomSessions belonging to a cohort
     * into CohortAttendanceSession columns so Schedule and Attendance Sheet stay unified.
     */
    public function syncCohortSessions(StudyCohort $cohort): void
    {
        $classroomSessions = ClassroomSession::where('cohort_id', $cohort->id)
            ->where('status', '!=', ClassroomSession::STATUS_CANCELLED)
            ->orderByRaw('COALESCE(scheduled_at, created_at) asc')
            ->orderBy('id', 'asc')
            ->get();

        if ($classroomSessions->isEmpty()) {
            return;
        }

        $existingByClassroomId = CohortAttendanceSession::where('cohort_id', $cohort->id)
            ->whereNotNull('classroom_session_id')
            ->get()
            ->keyBy('classroom_session_id');

        $seq = 1;
        foreach ($classroomSessions as $cs) {
            $scheduled = $cs->scheduled_at ?? $cs->created_at ?? now();
            $monthKey = $scheduled->format('Y-m');
            $sessionDate = $scheduled->toDateString();
            $category = $cs->session_category ?? ClassroomSession::CATEGORY_REGULAR;
            $sessionNum = $cs->session_number ?? $seq;

            $existing = $existingByClassroomId->get($cs->id);
            if ($existing) {
                $needsUpdate =
                    $existing->label !== $cs->title ||
                    $existing->month_key !== $monthKey ||
                    $existing->session_date?->format('Y-m-d') !== $sessionDate ||
                    $existing->scheduled_at?->toIso8601String() !== $scheduled->toIso8601String() ||
                    $existing->session_number !== $sessionNum ||
                    $existing->session_category !== $category;

                if ($needsUpdate) {
                    $existing->update([
                        'label' => $cs->title,
                        'month_key' => $monthKey,
                        'session_date' => $sessionDate,
                        'scheduled_at' => $scheduled,
                        'session_number' => $sessionNum,
                        'session_category' => $category,
                        'extra_price_dzd' => (float) ($cs->extra_price_dzd ?? 0),
                    ]);
                }
            } else {
                CohortAttendanceSession::create([
                    'cohort_id' => $cohort->id,
                    'classroom_session_id' => $cs->id,
                    'month_key' => $monthKey,
                    'label' => $cs->title,
                    'session_number' => $sessionNum,
                    'session_category' => $category,
                    'extra_price_dzd' => (float) ($cs->extra_price_dzd ?? 0),
                    'session_date' => $sessionDate,
                    'scheduled_at' => $scheduled,
                ]);
            }

            if ($category === ClassroomSession::CATEGORY_REGULAR) {
                $seq++;
            }
        }
    }
}
