<?php

namespace App\Filament\Resources\SupportCases\Pages;

use App\Filament\Resources\SupportCases\SupportCaseResource;
use Filament\Resources\Pages\ViewRecord;

/** One complaint or question: the conversation, the receipt it is about, and every decision. */
class ViewSupportCase extends ViewRecord
{
    protected static string $resource = SupportCaseResource::class;

    public function getTitle(): string
    {
        return ($this->record->order_id ? 'شكوى رقم ' : 'طلب دعم رقم ') . "{$this->record->id}: {$this->record->reasonLabel()}";
    }

    protected function getHeaderActions(): array
    {
        return SupportCaseResource::tools();
    }
}
