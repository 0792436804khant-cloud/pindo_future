<?php

namespace App\Services\Streaming;

use App\Models\LiveAlert;
use App\Models\MediaServer;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

/** Asks our media servers whether they work, and tells the control center when one stops. */
class MediaServerHealth
{
    public function __construct(private readonly LiveKitRoomService $rooms) {}

    /** Every server in use, whatever the time of the last check. Run every minute. */
    public function checkAll(): void
    {
        MediaServer::query()
            ->where(fn ($q) => $q->where('is_enabled', true)->orWhereHas('sessions', fn ($s) => $s->where('media_seats', '>', 0)))
            ->orderBy('id')
            ->get()
            ->each(fn (MediaServer $server) => $this->check($server));
    }

    /** Checks the server unless someone else did a few seconds ago (a whole class joins at once). */
    public function checkIfDue(MediaServer $server): MediaServer
    {
        $seconds = (int) config('streaming.servers.check_every_seconds');

        return Cache::add("media-server-check:{$server->id}", 1, $seconds)
            ? $this->check($server)
            : $server->refresh();
    }

    public function check(MediaServer $server): MediaServer
    {
        try {
            $rooms = $this->rooms->forServer($server)
                ->withTimeout((int) config('streaming.servers.check_timeout_seconds'))
                ->listRooms();
        } catch (Throwable $e) {
            return $this->failed($server, $e);
        }

        $server->forceFill([
            'failures' => 0,
            'failing_since' => null,
            'last_error' => null,
            'checked_at' => now(),
            'rooms_count' => count($rooms),
            'participants_count' => (int) collect($rooms)->sum(fn ($r) => (int) ($r['numParticipants'] ?? $r['num_participants'] ?? 0)),
        ])->save();
        LiveAlert::open()->where('dedupe_key', $this->alertKey($server))->update(['resolved_at' => now()]);

        return $server;
    }

    private function failed(MediaServer $server, Throwable $e): MediaServer
    {
        // Counted in the database: two checks may fail at the same time.
        MediaServer::whereKey($server->id)->whereNull('failing_since')->update(['failing_since' => now()]);
        MediaServer::whereKey($server->id)->increment('failures', 1, [
            'checked_at' => now(),
            'last_error' => Str::limit($e->getMessage(), 240, ''),
        ]);
        $server->refresh();
        Log::warning("Media server {$server->id} did not answer ({$server->failures}): {$e->getMessage()}");

        // A server paused by the admin only matters while classes are still on it.
        if ($server->isDown() && ($server->is_enabled || $server->runningSessions()->exists())) {
            LiveAlert::reopen(LiveAlert::SERVER_DOWN, 'critical', $this->alertKey($server),
                "خادم البث «{$server->name}» لا يجيب. الحصص الجديدة تذهب إلى الخوادم الأخرى تلقائياً.",
                ['media_server_id' => $server->id]);
        }

        return $server;
    }

    private function alertKey(MediaServer $server): string
    {
        return LiveAlert::SERVER_DOWN . ":{$server->id}";
    }
}
