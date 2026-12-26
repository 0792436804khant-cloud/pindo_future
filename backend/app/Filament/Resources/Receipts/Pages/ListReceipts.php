<?php

namespace App\Filament\Resources\Receipts\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\Receipts\ReceiptResource;
use App\Services\Payments\ReceiptQueue;
use Filament\Actions\Action;
use Filament\Resources\Pages\ListRecords;
use Filament\Support\Icons\Heroicon;

class ListReceipts extends ListRecords
{
    protected static string $resource = ReceiptResource::class;

    public function getSubheading(): ?string
    {
        ['waiting' => $waiting, 'late' => $late] = app(ReceiptQueue::class)->counts();

        return "بانتظار المراجعة: {$waiting}" . ($late > 0 ? "، تجاوزت مهلتها: {$late}" : '');
    }

    protected function getHeaderActions(): array
    {
        return [
            Action::make('start')->label('ابدأ المراجعة بالترتيب')->icon(Heroicon::OutlinedPlay)
                ->visible(fn () => AdminGate::allows('receipts.approve') && app(ReceiptQueue::class)->next() !== null)
                ->url(fn () => ($first = app(ReceiptQueue::class)->next()) ? ReceiptResource::getUrl('view', ['record' => $first]) : null),
            Action::make('export')->label('تصدير CSV')->icon(Heroicon::OutlinedArrowDownTray)->color('gray')
                ->visible(fn () => AdminGate::allows('finance.export'))
                ->url(fn () => route('control.exports', ['type' => 'orders']), shouldOpenInNewTab: true),
        ];
    }
}
