<?php

namespace App\Filament\Resources\MediaServers\Widgets;

use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Models\ClassroomSession;
use App\Models\MediaServer;
use App\Services\Streaming\MediaServerStats;
use Filament\Support\Icons\Heroicon;
use Filament\Widgets\StatsOverviewWidget;
use Filament\Widgets\StatsOverviewWidget\Stat;

/** The balance of all the servers together, now. */
class MediaServerBalance extends StatsOverviewWidget
{
    protected ?string $pollingInterval = '10s';

    protected int | string | array $columnSpan = 'full';

    public static function canView(): bool
    {
        return MediaServerResource::canViewAny();
    }

    protected function getStats(): array
    {
        $stats = app(MediaServerStats::class);
        $balance = $stats->balance();
        $running = ClassroomSession::where('media_seats', '>', 0)->get(['media_server_id', 'media_seats', 'live_participants_count']);
        $onDefault = $running->whereNull('media_server_id')->count();
        $troubled = MediaServer::where('is_enabled', true)->whereNotNull('failing_since')->count();
        $color = MediaServerResource::levelColor($balance['percent']);
        $none = $balance['servers'] === 0;

        return [
            Stat::make('الأماكن الباقية', $none ? '—' : number_format($balance['free']))
                ->description($none ? 'لا يوجد خادم خاص يعمل الآن' : 'أكبر فوج يتسع له خادم الآن: ' . $balance['largest_free'] . ' تلميذاً')
                ->icon(Heroicon::OutlinedBattery50)
                ->color($none ? 'gray' : $color),
            Stat::make('الامتلاء', $none ? '—' : $balance['percent'] . '%')
                ->description($none ? 'الحصص على الخادم الحالي' : "{$balance['reserved']} محجوز من {$balance['capacity']}، والتنبيه عند {$stats->nearFullPercent()}%")
                ->descriptionIcon($none || $color === 'primary' ? null : Heroicon::OutlinedExclamationTriangle)
                ->icon(Heroicon::OutlinedChartPie)
                ->color($none ? 'gray' : $color),
            Stat::make('حصص جارية', $running->count())
                ->description($running->sum('live_participants_count') . ' متصل الآن' . ($onDefault > 0 ? "، منها {$onDefault} على الخادم الحالي" : ''))
                ->icon(Heroicon::OutlinedSignal)
                ->color('gray'),
            Stat::make('خوادم تستقبل الحصص', $balance['servers'])
                ->description($troubled > 0 ? "{$troubled} لا يجيب" : 'لا يوجد عطل')
                ->descriptionIcon($troubled > 0 ? Heroicon::OutlinedExclamationTriangle : Heroicon::OutlinedCheckCircle)
                ->icon(Heroicon::OutlinedServerStack)
                ->color($troubled > 0 ? 'danger' : 'success'),
        ];
    }
}
