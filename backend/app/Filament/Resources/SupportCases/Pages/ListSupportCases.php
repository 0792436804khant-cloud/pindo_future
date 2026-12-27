<?php

namespace App\Filament\Resources\SupportCases\Pages;

use App\Filament\Resources\SupportCases\SupportCaseResource;
use App\Models\SupportCase;
use Filament\Resources\Pages\ListRecords;

class ListSupportCases extends ListRecords
{
    protected static string $resource = SupportCaseResource::class;

    public function getSubheading(): ?string
    {
        return 'تنتظر ردك: ' . SupportCase::waitingForStaff()->count() . '، وتنتظر رد أصحابها: ' . SupportCase::open()->where('waiting_on', SupportCase::WAITING_USER)->count();
    }
}
