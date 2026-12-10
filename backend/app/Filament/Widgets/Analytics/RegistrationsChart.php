<?php

namespace App\Filament\Widgets\Analytics;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\ReportsService;
use Filament\Widgets\ChartWidget;

class RegistrationsChart extends ChartWidget
{
    protected ?string $heading = 'التسجيلات الجديدة شهرياً';

    protected ?string $maxHeight = '300px';

    public static function canView(): bool
    {
        return AdminGate::allows('reports.view');
    }

    protected function getType(): string
    {
        return 'line';
    }

    protected function getData(): array
    {
        $rows = app(ReportsService::class)->monthlyRegistrations(12);

        return [
            'datasets' => [
                ['label' => 'تلاميذ', 'data' => array_column($rows, 'students'), 'borderColor' => '#6366f1', 'tension' => 0.3],
                ['label' => 'أساتذة', 'data' => array_column($rows, 'teachers'), 'borderColor' => '#f59e0b', 'tension' => 0.3],
                ['label' => 'أولياء', 'data' => array_column($rows, 'parents'), 'borderColor' => '#10b981', 'tension' => 0.3],
            ],
            'labels' => array_column($rows, 'month'),
        ];
    }
}
