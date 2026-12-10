<?php

namespace App\Filament\Widgets\Analytics;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\ReportsService;
use Filament\Widgets\ChartWidget;

class StudentsByLevelChart extends ChartWidget
{
    protected ?string $heading = 'التلاميذ حسب المستوى';

    protected ?string $maxHeight = '300px';

    public static function canView(): bool
    {
        return AdminGate::allows('reports.view');
    }

    protected function getType(): string
    {
        return 'doughnut';
    }

    protected function getData(): array
    {
        $levels = app(ReportsService::class)->studentsByLevel();
        $palette = ['#6366f1', '#10b981', '#f59e0b', '#ef4444', '#0ea5e9', '#8b5cf6', '#14b8a6', '#f97316', '#84cc16', '#64748b'];

        return [
            'datasets' => [[
                'data' => array_values($levels),
                'backgroundColor' => array_map(fn ($i) => $palette[$i % count($palette)], array_keys(array_values($levels))),
            ]],
            'labels' => array_keys($levels),
        ];
    }

    protected function getOptions(): array
    {
        return ['scales' => ['x' => ['display' => false], 'y' => ['display' => false]]];
    }
}
