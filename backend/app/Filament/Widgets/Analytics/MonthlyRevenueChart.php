<?php

namespace App\Filament\Widgets\Analytics;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\ReportsService;
use Filament\Widgets\ChartWidget;

class MonthlyRevenueChart extends ChartWidget
{
    protected ?string $heading = 'المداخيل الشهرية (12 شهراً)';

    protected ?string $maxHeight = '300px';

    public static function canView(): bool
    {
        return AdminGate::allows('reports.view');
    }

    protected function getType(): string
    {
        return 'bar';
    }

    protected function getData(): array
    {
        $rows = app(ReportsService::class)->monthlyRevenue(12);

        return [
            'datasets' => [
                ['label' => 'صافي الأساتذة (دج)', 'data' => array_column($rows, 'teacher_net'), 'backgroundColor' => '#818cf8', 'stack' => 's'],
                ['label' => 'عمولة المنصة (دج)', 'data' => array_column($rows, 'platform_fee'), 'backgroundColor' => '#10b981', 'stack' => 's'],
            ],
            'labels' => array_column($rows, 'month'),
        ];
    }

    protected function getOptions(): array
    {
        return ['scales' => ['x' => ['stacked' => true], 'y' => ['stacked' => true]]];
    }
}
