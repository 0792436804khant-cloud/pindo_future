<?php

namespace App\Filament\Widgets;

use App\Filament\Concerns\AdminGate;
use App\Models\TeacherEarning;
use Filament\Widgets\ChartWidget;

class RevenueChart extends ChartWidget
{
    protected static ?int $sort = 3;

    protected ?string $heading = 'المداخيل وعمولة المنصة (آخر 30 يوماً)';

    protected ?string $maxHeight = '280px';

    protected int | string | array $columnSpan = ['md' => 2, 'xl' => 2];

    public static function canView(): bool
    {
        return AdminGate::allows('reports.view', 'finance.export');
    }

    protected function getType(): string
    {
        return 'line';
    }

    protected function getData(): array
    {
        $rows = TeacherEarning::where('created_at', '>=', now()->subDays(29)->startOfDay())
            ->get(['created_at', 'gross_amount', 'platform_fee'])
            ->groupBy(fn ($e) => $e->created_at->format('Y-m-d'));

        $labels = [];
        $gross = [];
        $fee = [];
        for ($i = 29; $i >= 0; $i--) {
            $day = now()->subDays($i)->format('Y-m-d');
            $labels[] = now()->subDays($i)->format('m/d');
            $gross[] = (float) ($rows[$day] ?? collect())->sum('gross_amount');
            $fee[] = (float) ($rows[$day] ?? collect())->sum('platform_fee');
        }

        return [
            'datasets' => [
                ['label' => 'المداخيل (دج)', 'data' => $gross, 'borderColor' => '#6366f1', 'backgroundColor' => 'rgba(99,102,241,0.12)', 'fill' => true, 'tension' => 0.3],
                ['label' => 'عمولة المنصة (دج)', 'data' => $fee, 'borderColor' => '#10b981', 'backgroundColor' => 'transparent', 'tension' => 0.3],
            ],
            'labels' => $labels,
        ];
    }
}
