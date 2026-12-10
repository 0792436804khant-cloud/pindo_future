<?php

namespace App\Filament\Resources\Receipts\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\Receipts\ReceiptResource;
use Filament\Actions\Action;
use Filament\Resources\Pages\ListRecords;
use Filament\Support\Icons\Heroicon;

class ListReceipts extends ListRecords
{
    protected static string $resource = ReceiptResource::class;

    protected function getHeaderActions(): array
    {
        return [
            Action::make('export')->label('تصدير CSV')->icon(Heroicon::OutlinedArrowDownTray)->color('gray')
                ->visible(fn () => AdminGate::allows('finance.export'))
                ->url(fn () => route('control.exports', ['type' => 'orders']), shouldOpenInNewTab: true),
        ];
    }
}
