<?php

namespace App\Services\Streaming;

use App\Models\ClassroomSession;
use App\Models\LiveAlert;
use App\Models\MediaServer;
use App\Models\MediaServerDailyStat;
use App\Services\Admin\PlatformSettings;
use Illuminate\Support\Carbon;
use Illuminate\Support\Collection;

/** The balance of our media servers: places taken and left, day by day, and the warning before the end. */
class MediaServerStats
{
    public const NEAR_FULL_SETTING = 'live.servers_near_full_percent';

    private const TIMEZONE = 'Africa/Algiers';

    public function __construct(
        private readonly MediaServerAllocator $allocator,
        private readonly PlatformSettings $settings,
    ) {}

    /**
     * Places on the servers that take new classes now. A stopped or paused server has none to offer.
     *
     * @return array{servers: int, capacity: int, reserved: int, free: int, percent: int, largest_free: int}
     */
    public function balance(): array
    {
        $servers = MediaServer::available()->get(['id', 'capacity']);
        $load = $this->allocator->load();
        $free = $servers->map(fn (MediaServer $s) => max(0, $s->capacity - ($load[$s->id] ?? 0)));
        $capacity = (int) $servers->sum('capacity');
        $reserved = (int) $servers->sum(fn (MediaServer $s) => $load[$s->id] ?? 0);

        return [
            'servers' => $servers->count(),
            'capacity' => $capacity,
            'reserved' => $reserved,
            'free' => (int) $free->sum(),
            'percent' => self::percent($reserved, $capacity),
            // A class is never cut in two, so this is the biggest class that still fits.
            'largest_free' => (int) $free->max(),
        ];
    }

    public static function percent(int $reserved, int $capacity): int
    {
        return $capacity > 0 ? (int) floor($reserved * 100 / $capacity) : 0;
    }

    public function nearFullPercent(): int
    {
        return $this->settings->int(self::NEAR_FULL_SETTING);
    }

    /** Raises the "nearly full" alert, and closes it once there is room again. Run every minute. */
    public function warn(): void
    {
        $balance = $this->balance();
        if ($balance['capacity'] === 0 || $balance['percent'] < $this->nearFullPercent()) {
            LiveAlert::open()->where('type', LiveAlert::SERVERS_NEAR_FULL)->update(['resolved_at' => now()]);

            return;
        }

        $message = $balance['free'] > 0
            ? "خوادم البث قاربت الامتلاء: {$balance['reserved']} من {$balance['capacity']} مكاناً ({$balance['percent']}%). أكبر فوج يتسع له خادم الآن: {$balance['largest_free']} تلميذاً."
            : "خوادم البث ممتلئة: {$balance['reserved']} من {$balance['capacity']} مكاناً. تحتاج إلى خادم جديد.";
        $alert = LiveAlert::reopen(LiveAlert::SERVERS_NEAR_FULL, $balance['free'] > 0 ? 'warning' : 'critical',
            LiveAlert::SERVERS_NEAR_FULL, $message, $balance);
        if ($alert->resolved_at === null && $alert->message !== $message) {
            $alert->update(['message' => $message, 'severity' => $balance['free'] > 0 ? 'warning' : 'critical', 'data' => $balance]);
        }
    }

    /** Keeps the highest numbers of the day. Run every minute. */
    public function record(): void
    {
        $load = $this->allocator->load();
        $running = ClassroomSession::where('media_seats', '>', 0)->get(['id', 'media_seats', 'live_participants_count']);
        $today = Carbon::now(self::TIMEZONE);
        $openedToday = ClassroomSession::where('media_assigned_at', '>=', $today->copy()->startOfDay()->utc())
            ->selectRaw('media_server_id, count(*) as n')->groupBy('media_server_id')->get();
        $servers = MediaServer::orderBy('id')->get();

        foreach ($servers as $server) {
            $this->keep($today, "server:{$server->id}", $server->id, [
                'capacity' => $server->capacity,
                'peak_seats' => $load[$server->id] ?? 0,
                'peak_participants' => $server->isFailing() ? 0 : $server->participants_count,
                'classes_count' => (int) $openedToday->firstWhere('media_server_id', $server->id)?->n,
            ], $server->isFailing() && $server->is_enabled);
        }

        // Every class, those of the default server too: this is what the platform really needs.
        $this->keep($today, MediaServerDailyStat::SCOPE_ALL, null, [
            'capacity' => (int) $servers->where('is_enabled', true)->sum('capacity'),
            'peak_seats' => (int) $running->sum(fn ($s) => max($s->media_seats, $s->live_participants_count - 1)),
            'peak_participants' => (int) $running->sum('live_participants_count'),
            'classes_count' => (int) $openedToday->sum('n'),
        ]);
    }

    /**
     * The last days, oldest first, with zeros on days without a row.
     *
     * @return list<array{day: Carbon, peak_seats: int, capacity: int, classes_count: int}>
     */
    public function history(int $days = 30): array
    {
        $first = Carbon::now(self::TIMEZONE)->startOfDay()->subDays($days - 1);
        $rows = MediaServerDailyStat::where('scope', MediaServerDailyStat::SCOPE_ALL)
            ->where('day', '>=', $first->toDateString())->get()
            ->keyBy(fn (MediaServerDailyStat $r) => substr((string) $r->day, 0, 10));

        return array_map(function (int $i) use ($first, $rows) {
            $day = $first->copy()->addDays($i);
            $row = $rows[$day->toDateString()] ?? null;

            return [
                'day' => $day,
                'peak_seats' => (int) $row?->peak_seats,
                'capacity' => (int) $row?->capacity,
                'classes_count' => (int) $row?->classes_count,
            ];
        }, range(0, $days - 1));
    }

    /**
     * What each server did over the last days: [server id => totals].
     *
     * @return Collection<int, array{classes: int, peak_seats: int, down_minutes: int}>
     */
    public function perServer(int $days = 30): Collection
    {
        return MediaServerDailyStat::whereNotNull('media_server_id')
            ->where('day', '>=', Carbon::now(self::TIMEZONE)->subDays($days - 1)->toDateString())
            ->selectRaw('media_server_id, sum(classes_count) as classes, max(peak_seats) as peak, sum(down_minutes) as down')
            ->groupBy('media_server_id')->get()
            ->mapWithKeys(fn ($r) => [$r->media_server_id => [
                'classes' => (int) $r->classes, 'peak_seats' => (int) $r->peak, 'down_minutes' => (int) $r->down,
            ]]);
    }

    private function keep(Carbon $day, string $scope, ?int $serverId, array $now, bool $down = false): void
    {
        $row = MediaServerDailyStat::firstOrNew(['day' => $day->toDateString(), 'scope' => $scope], ['media_server_id' => $serverId]);
        $row->fill([
            'capacity' => $now['capacity'],
            'peak_seats' => max((int) $row->peak_seats, $now['peak_seats']),
            'peak_participants' => max((int) $row->peak_participants, $now['peak_participants']),
            // A class that changes server is counted where it ends up.
            'classes_count' => max((int) $row->classes_count, $now['classes_count']),
            'down_minutes' => (int) $row->down_minutes + ($down ? 1 : 0),
        ])->save();
    }
}
