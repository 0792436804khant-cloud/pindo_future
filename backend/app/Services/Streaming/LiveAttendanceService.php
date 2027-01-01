<?php

namespace App\Services\Streaming;

use App\Models\ClassroomAttendance;
use App\Models\ClassroomSession;
use App\Models\LiveEvent;
use App\Models\User;
use Illuminate\Support\Carbon;
use Illuminate\Support\Facades\DB;

/**
 * Attendance as LiveKit saw it: who was really connected to the class, and for how long.
 *
 * One row per person and class, always recomputed from all their connections in live_events. A
 * phone that drops and comes back, webhooks that arrive twice or in the wrong order, and two
 * devices at the same time therefore never count more than the time the person was there.
 *
 * Subscription quotas (cohort_members.sessions_attended) are not touched here; ClassSettlementService reads these rows.
 */
class LiveAttendanceService
{
    /** @param string $identity LiveKit identity, "student_12" or "teacher_3"; others are ignored. */
    public function refresh(ClassroomSession $session, string $identity): ?ClassroomAttendance
    {
        if (! preg_match('/^(student|teacher)_(\d+)$/', $identity, $match)) {
            return null;
        }
        [, $role, $userId] = $match;
        if (! User::whereKey($userId)->exists()) {
            return null;
        }

        return DB::transaction(function () use ($session, $identity, $role, $userId) {
            // One at a time per class, so that two webhooks never create two rows.
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();

            $connections = $this->connections($session, $identity);
            if ($connections === []) {
                return null;
            }

            $row = ClassroomAttendance::where('session_id', $session->session_id)
                ->where('user_id', $userId)
                ->oldest('id')
                ->first() ?? new ClassroomAttendance([
                    'session_id' => $session->session_id,
                    'user_id' => $userId,
                    'role' => $role,
                ]);
            $present = in_array(null, array_column($connections, 'left'), true);
            $row->fill([
                'joined_at' => min(array_column($connections, 'joined')),
                'left_at' => $present ? null : max(array_column($connections, 'left')),
                'duration_seconds' => $this->secondsPresent($connections),
            ])->save();

            return $row;
        });
    }

    /** The class is over: whoever never sent a "left" event leaves now. */
    public function closeAll(ClassroomSession $session): void
    {
        LiveEvent::where('classroom_session_id', $session->id)
            ->where('event', 'participant_joined')
            ->distinct()
            ->pluck('participant_identity')
            ->filter()
            ->each(fn (string $identity) => $this->refresh($session, $identity));
    }

    /**
     * Every connection of this person, oldest first. `left` is null while it is still open.
     *
     * @return list<array{joined: Carbon, left: Carbon|null}>
     */
    private function connections(ClassroomSession $session, string $identity): array
    {
        $events = LiveEvent::where('classroom_session_id', $session->id)
            ->where('participant_identity', $identity)
            ->whereIn('event', ['participant_joined', 'participant_left'])
            ->orderBy('occurred_at')
            ->get(['event', 'participant_sid', 'occurred_at', 'payload']);
        $finishes = LiveEvent::where('classroom_session_id', $session->id)
            ->where('event', 'room_finished')
            ->orderBy('occurred_at')
            ->pluck('occurred_at');

        return $events->groupBy('participant_sid')
            ->map(function ($ofConnection) use ($finishes) {
                $joined = $ofConnection->firstWhere('event', 'participant_joined')?->occurred_at;
                $left = $ofConnection->firstWhere('event', 'participant_left');
                // The "joined" webhook may be late or lost: "left" also says when they came in.
                $joinedAt = $left?->payload['participant']['joinedAt'] ?? null;
                $joined ??= is_numeric($joinedAt) && $joinedAt > 0
                    ? Carbon::createFromTimestamp((int) $joinedAt)
                    : $left?->occurred_at;

                return [
                    'joined' => $joined,
                    'left' => $left?->occurred_at ?? $finishes->first(fn (Carbon $at) => $at->gte($joined)),
                ];
            })
            ->sortBy('joined')
            ->values()
            ->all();
    }

    /** Time covered by at least one closed connection; overlaps count once. */
    private function secondsPresent(array $connections): int
    {
        $total = 0;
        $until = null;
        foreach ($connections as ['joined' => $joined, 'left' => $left]) {
            if ($left === null) {
                continue;
            }
            $from = $until !== null && $until->gt($joined) ? $until : $joined;
            if ($left->gt($from)) {
                $total += (int) $from->diffInSeconds($left);
                $until = $left;
            }
        }

        return $total;
    }
}
