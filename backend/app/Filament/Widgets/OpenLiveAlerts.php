<?php

namespace App\Filament\Widgets;

use App\Filament\Concerns\AdminGate;
use App\Models\LiveAlert;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Filament\Widgets\TableWidget;

class OpenLiveAlerts extends TableWidget
{
    protected static ?int $sort = 2;

    protected ?string $pollingInterval = '10s';

    protected int | string | array $columnSpan = ['md' => 2, 'xl' => 1];

    public static function canView(): bool
    {
        return AdminGate::allows('live.view');
    }

    public function table(Table $table): Table
    {
        return $table
            ->heading('تنبيهات البث المفتوحة')
            ->query(LiveAlert::query()->open()->latest())
            ->paginated([5])
            ->columns([
                TextColumn::make('type')->label('النوع')->badge()
                    ->formatStateUsing(fn ($state) => LiveAlert::LABELS[$state] ?? $state)
                    ->color(fn (LiveAlert $r) => match ($r->severity) { 'critical' => 'danger', 'warning' => 'warning', default => 'info' }),
                TextColumn::make('message')->label('التفاصيل')->wrap()->limit(90),
                TextColumn::make('created_at')->label('منذ')->since(),
            ])
            ->emptyStateHeading('لا توجد تنبيهات مفتوحة')
            ->recordActions([
                \Filament\Actions\Action::make('resolve')->label('تمت المعالجة')->icon(\Filament\Support\Icons\Heroicon::OutlinedCheckCircle)
                    ->color('success')->size('sm')
                    ->action(fn (LiveAlert $record) => app(\App\Services\Admin\LiveOpsService::class)->resolveAlert($record, AdminGate::user())),
            ]);
    }
}
