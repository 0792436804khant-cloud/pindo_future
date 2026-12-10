<?php

namespace App\Filament\Resources\Payouts\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\Payouts\PayoutResource;
use Filament\Actions\Action;
use Filament\Resources\Pages\ListRecords;
use Filament\Support\Icons\Heroicon;

class ListPayouts extends ListRecords
{
    protected static string $resource = PayoutResource::class;

    protected function getHeaderActions(): array
    {
        return [
            Action::make('export')->label('تصدير CSV')->icon(Heroicon::OutlinedArrowDownTray)->color('gray')
                ->visible(fn () => AdminGate::allows('finance.export'))
                ->url(fn () => route('control.exports', ['type' => 'payouts']), shouldOpenInNewTab: true),
            Action::make('exportEarnings')->label('أرباح الأساتذة CSV')->icon(Heroicon::OutlinedArrowDownTray)->color('gray')
                ->visible(fn () => AdminGate::allows('finance.export'))
                ->url(fn () => route('control.exports', ['type' => 'earnings']), shouldOpenInNewTab: true),
        ];
    }
}
