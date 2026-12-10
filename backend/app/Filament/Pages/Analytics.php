<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\AdminGate;
use App\Filament\Widgets\Analytics\MonthlyRevenueChart;
use App\Filament\Widgets\Analytics\RegistrationsChart;
use App\Filament\Widgets\Analytics\StudentsByLevelChart;
use App\Services\Admin\ReportsService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

/** Platform growth, revenue, teacher performance and cohort fill; every table can be exported. */
class Analytics extends Page
{
    protected string $view = 'filament.pages.analytics';

    protected static ?string $slug = 'analytics';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedChartBar;

    protected static string | UnitEnum | null $navigationGroup = 'التحليلات';

    protected static ?string $navigationLabel = 'التقارير';

    protected static ?string $title = 'التقارير والتحليلات';

    protected static ?int $navigationSort = 2;

    public static function canAccess(): bool
    {
        return AdminGate::allows('reports.view');
    }

    protected function getHeaderWidgets(): array
    {
        return [MonthlyRevenueChart::class, RegistrationsChart::class, StudentsByLevelChart::class];
    }

    public function getHeaderWidgetsColumns(): int | array
    {
        return ['md' => 2, 'xl' => 3];
    }

    protected function getHeaderActions(): array
    {
        $export = fn (string $type, string $label, string $permission) => Action::make('export_' . $type)->label($label)
            ->visible(fn () => AdminGate::allows($permission))
            ->url(fn () => route('control.exports', ['type' => $type]), shouldOpenInNewTab: true);

        return [
            ActionGroup::make([
                $export('teachers', 'أداء الأساتذة', 'reports.export'),
                $export('wilayas', 'التوزيع حسب الولايات', 'reports.export'),
                $export('cohorts', 'امتلاء الأفواج', 'reports.export'),
                $export('registrations', 'التسجيلات الشهرية', 'reports.export'),
                $export('revenue', 'المداخيل الشهرية', 'finance.export'),
            ])->label('تصدير CSV')->icon(Heroicon::OutlinedArrowDownTray)->button()->color('gray'),
        ];
    }

    protected function getViewData(): array
    {
        $reports = app(ReportsService::class);

        return [
            'teachers' => $reports->topTeachers(15),
            'cohorts' => array_slice($reports->cohortFill(), 0, 15),
            'wilaya' => fn ($code) => AdminFormat::wilaya($code),
            'showMoney' => AdminGate::allows('finance.export', 'payouts.view'),
        ];
    }
}
