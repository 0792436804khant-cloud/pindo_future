<?php

namespace App\Filament\Resources\ContentReports\Pages;

use App\Filament\Resources\ContentReports\ContentReportResource;
use Filament\Resources\Pages\ViewRecord;

/** Everything known about one report, and every tool to handle it. */
class ViewContentReport extends ViewRecord
{
    protected static string $resource = ContentReportResource::class;

    public function getTitle(): string
    {
        return "بلاغ رقم {$this->record->id}: {$this->record->reasonLabel()}";
    }

    public function getSubheading(): ?string
    {
        return $this->record->isOpen()
            ? 'استعمل الأدوات التي تحتاجها. لا شيء منها يغلق البلاغ إلا «إنهاء البلاغ».'
            : 'انتهى هذا البلاغ. يمكنك إعادة فتحه.';
    }

    protected function getHeaderActions(): array
    {
        return ContentReportResource::tools();
    }
}
