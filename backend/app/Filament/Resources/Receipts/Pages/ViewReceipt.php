<?php

namespace App\Filament\Resources\Receipts\Pages;

use App\Filament\Resources\Receipts\ReceiptResource;
use App\Models\Order;
use App\Services\Payments\ReceiptQueue;
use Filament\Actions\Action;
use Filament\Resources\Pages\ViewRecord;
use Filament\Support\Icons\Heroicon;

/** One receipt at a time; answering it opens the next one. */
class ViewReceipt extends ViewRecord
{
    protected static string $resource = ReceiptResource::class;

    public function getSubheading(): ?string
    {
        if ($this->record->status !== Order::STATUS_PENDING) {
            return null;
        }
        $waiting = app(ReceiptQueue::class)->counts()['waiting'];

        return collect([ReceiptResource::timeLeft($this->record), "بانتظار المراجعة: {$waiting}"])->filter()->implode(' · ');
    }

    protected function getHeaderActions(): array
    {
        return [
            ReceiptResource::approveAction(),
            ReceiptResource::rejectAction(),
            Action::make('next')->label('التالي')->icon(Heroicon::OutlinedArrowLeft)->color('gray')
                ->visible(fn () => app(ReceiptQueue::class)->next($this->record) !== null)
                ->url(fn () => ($next = app(ReceiptQueue::class)->next($this->record)) ? ReceiptResource::getUrl('view', ['record' => $next]) : null),
        ];
    }
}
