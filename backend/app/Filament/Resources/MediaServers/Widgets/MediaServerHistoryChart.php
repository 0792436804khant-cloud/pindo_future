<?php

namespace App\Filament\Resources\MediaServers\Widgets;

use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Services\Streaming\MediaServerStats;
use Filament\Widgets\ChartWidget;

/** The most places needed at the same time each day, against the places we own. */
class MediaServerHistoryChart extends ChartWidget
{
    protected ?string $heading = 'أكثر عدد أماكن احتجناه في نفس الوقت كل يوم (30 يوماً)';

    protected ?string $description = 'إذا اقتربت الأعمدة من الخط، حان وقت خادم جديد.';

    protected ?string $maxHeight = '260px';

    protected ?string $pollingInterval = '60s';

    protected int | string | array $columnSpan = 'full';

    public static function canView(): bool
    {
        return MediaServerResource::canViewAny();
    }

    protected function getType(): string
    {
        return 'bar';
    }

    protected function getData(): array
    {
        $days = app(MediaServerStats::class)->history(30);

        return [
            'datasets' => [
                ['label' => 'أماكن الخوادم', 'type' => 'line', 'data' => array_column($days, 'capacity'), 'borderColor' => '#94a3b8', 'backgroundColor' => '#94a3b8', 'borderWidth' => 2, 'pointRadius' => 0, 'pointHitRadius' => 12, 'stepped' => 'middle', 'order' => 0],
                ['label' => 'الأماكن المحجوزة', 'data' => array_column($days, 'peak_seats'), 'backgroundColor' => '#6366f1', 'borderWidth' => 0, 'borderRadius' => 4, 'maxBarThickness' => 22, 'order' => 1],
            ],
            'labels' => array_map(fn ($d) => $d['day']->format('m/d'), $days),
        ];
    }

    protected function getOptions(): array
    {
        return [
            'interaction' => ['mode' => 'index', 'intersect' => false],
            'scales' => [
                'y' => ['beginAtZero' => true, 'ticks' => ['precision' => 0]],
                'x' => ['grid' => ['display' => false]],
            ],
        ];
    }
}
