<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\CohortMember;
use App\Models\Enrollment;
use App\Models\LiveAlert;
use App\Models\LiveEvent;
use App\Models\MediaServer;
use App\Models\SessionRecording;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;

/**
 * Chooses the media server of each live class, by itself, when the class is opened.
 *
 * The whole class goes to one server and holds a place there for every enrolled student until it
 * ends. Among the servers already in use, the one left with the fewest free places after taking the
 * class wins, so that the others stay free for bigger classes. Without any server in the control
 * center, classes use the default server of the environment, as before.
 */
class MediaServerAllocator
{
    public function __construct(
        private readonly MediaServerHealth $health,
        private readonly LiveKitTokenService $defaultServer,
    ) {}

    /** Gives the class its server, or a working one when its server is down. Safe to repeat. */
    public function assign(ClassroomSession $session): void
    {
        if ($session->isEnded()) {
            return;
        }

        $current = $session->mediaServer;
        if ($current) {
            $current = $this->health->checkIfDue($current);
        }
        if ($this->holdsPlaces($session) && ! $current?->isDown()) {
            return;
        }

        // Never hand a new class to a server that stopped a moment ago.
        MediaServer::available()->orderBy('id')->get()->each(fn (MediaServer $s) => $this->health->checkIfDue($s));

        DB::transaction(function () use ($session) {
            // One choice at a time, otherwise two classes could take the same free places.
            $servers = MediaServer::query()->orderBy('id')->lockForUpdate()->get();
            $fresh = ClassroomSession::whereKey($session->id)->lockForUpdate()->firstOrFail();
            $current = $servers->firstWhere('id', $fresh->media_server_id);

            // Someone else of the same class came first, or the class left and came back.
            $stays = $fresh->media_assigned_at !== null && ! $current?->isDown()
                && ($this->holdsPlaces($fresh) || $current === null || $current->is_enabled);

            if (! $fresh->isEnded() && ! ($stays && $this->holdsPlaces($fresh))) {
                $seats = $this->seatsFor($fresh);
                $server = $stays ? $current : $this->choose($servers, $seats, $fresh);
                if ($current && $server?->id !== $current->id && $current->isDown()) {
                    $this->leaveBrokenServer($fresh, $current);
                }
                $fresh->forceFill([
                    'media_server_id' => $server?->id,
                    'media_seats' => $seats,
                    'media_assigned_at' => now(),
                ])->save();
            }

            $session->forceFill($fresh->only(['media_server_id', 'media_seats', 'media_assigned_at', 'live_participants_count']))->syncOriginal();
            $session->unsetRelation('mediaServer');
        });
    }

    /** Frees the places of classes that are over without having been ended. Run every minute. */
    public function releaseFinished(): int
    {
        $released = 0;
        ClassroomSession::query()
            ->where('media_seats', '>', 0)
            ->where('live_participants_count', 0)
            ->get()
            ->filter(fn (ClassroomSession $s) => $s->isExpired() || $s->media_assigned_at?->lt(now()->subHours(12)))
            ->each(function (ClassroomSession $s) use (&$released) {
                $this->release($s);
                $released++;
            });

        return $released;
    }

    public function release(ClassroomSession $session): void
    {
        $session->forceFill(['media_seats' => 0])->save();
    }

    /** Places held on each server: [server id => students]. */
    public function load(): Collection
    {
        return ClassroomSession::query()
            ->where('media_seats', '>', 0)
            ->whereNotNull('media_server_id')
            ->get(['id', 'media_server_id', 'media_seats', 'live_participants_count'])
            ->groupBy('media_server_id')
            // A class with more people than expected counts for what it is (the teacher aside).
            ->map(fn (Collection $on) => (int) $on->sum(fn ($s) => max($s->media_seats, $s->live_participants_count - 1)));
    }

    /** Students who may enter this class, from the enrolment lists, before anyone joins. */
    public function seatsFor(ClassroomSession $session): int
    {
        if ($session->cohort_id) {
            $regular = ($session->session_category ?? ClassroomSession::CATEGORY_REGULAR) === ClassroomSession::CATEGORY_REGULAR;

            return max(1, CohortMember::where('cohort_id', $session->cohort_id)
                ->where('status', 'active')
                ->where(fn ($q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()))
                // Library-only students never enter a regular class.
                ->when($regular, fn ($q) => $q->where('live_access', true))
                ->count());
        }

        $session->loadMissing('lesson.module.course');
        $course = $session->lesson?->module?->course;
        if ($course) {
            return max(1, Enrollment::where('course_id', $course->id)->where('status', Enrollment::STATUS_ACTIVE)->count());
        }

        return (int) config('streaming.servers.open_class_seats');
    }

    /** Null means the default server of the environment. */
    private function choose(Collection $servers, int $seats, ClassroomSession $session): ?MediaServer
    {
        $available = $servers->filter(fn (MediaServer $s) => $s->is_enabled && ! $s->isFailing());
        if ($available->isEmpty()) {
            // Every server is stopped. A slow answer is better than none when there is no default.
            return $this->defaultServer->isConfigured()
                ? null
                : $servers->where('is_enabled', true)->sortBy('failures')->first();
        }

        $load = $this->load();
        $free = $available->mapWithKeys(fn (MediaServer $s) => [$s->id => $s->capacity - ($load[$s->id] ?? 0)]);
        $fits = $available->filter(fn (MediaServer $s) => $free[$s->id] >= $seats);
        if ($fits->isNotEmpty()) {
            return $fits->sortBy([
                fn (MediaServer $a, MediaServer $b) => (isset($load[$b->id]) <=> isset($load[$a->id])),
                fn (MediaServer $a, MediaServer $b) => $free[$a->id] <=> $free[$b->id],
                fn (MediaServer $a, MediaServer $b) => $a->id <=> $b->id,
            ])->first();
        }

        // A class is never refused.
        $server = $available->sortByDesc(fn (MediaServer $s) => $free[$s->id])->first();
        LiveAlert::reopen(LiveAlert::SERVERS_FULL, 'critical', LiveAlert::SERVERS_FULL . ":{$session->id}",
            "لا يوجد خادم بث فيه {$seats} مكاناً للحصة «{$session->title}». وُضعت في «{$server->name}» وفيه " . max(0, $free[$server->id]) . ' مكاناً. تحتاج إلى خادم جديد.',
            ['media_server_id' => $server->id, 'seats' => $seats, 'free' => $free[$server->id]], $session);

        return $server;
    }

    private function holdsPlaces(ClassroomSession $session): bool
    {
        return (int) $session->media_seats > 0;
    }

    /** The server stopped without saying goodbye: close there what will never be closed by it. */
    private function leaveBrokenServer(ClassroomSession $session, MediaServer $server): void
    {
        Log::warning("Class {$session->session_id} leaves media server {$server->id}, which is down.");

        // Attendance: everyone still connected left when the server stopped.
        LiveEvent::create([
            'classroom_session_id' => $session->id,
            'room' => $session->session_id,
            'event' => 'room_finished',
            'payload' => ['reason' => 'media_server_down', 'media_server_id' => $server->id],
            'occurred_at' => $server->failing_since ?? now(),
        ]);
        // Its recording is lost with it, and must not stop the new server from recording.
        SessionRecording::where('classroom_session_id', $session->id)
            ->where('processing_status', ServerRecordingService::STATUS_RECORDING)
            ->update(['processing_status' => 'failed', 'egress_status' => 'EGRESS_ABORTED', 'egress_error' => 'media server down']);
        $session->forceFill(['live_participants_count' => 0]);
    }
}
