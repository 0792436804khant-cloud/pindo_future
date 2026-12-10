<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use Filament\Pages\Dashboard as BaseDashboard;
use Filament\Support\Icons\Heroicon;

class Dashboard extends BaseDashboard
{
    protected static string | \BackedEnum | null $navigationIcon = Heroicon::OutlinedHome;

    protected static ?string $title = 'النظرة العامة';

    protected static ?string $navigationLabel = 'النظرة العامة';

    protected static ?int $navigationSort = -10;

    public static function canAccess(): bool
    {
        return AdminGate::allows('dashboard.view');
    }

    public function getWidgets(): array
    {
        return [
            \App\Filament\Widgets\OverviewStats::class,
            \App\Filament\Widgets\RevenueChart::class,
            \App\Filament\Widgets\OpenLiveAlerts::class,
        ];
    }

    public function getColumns(): int | array
    {
        return ['md' => 2, 'xl' => 3];
    }
}
