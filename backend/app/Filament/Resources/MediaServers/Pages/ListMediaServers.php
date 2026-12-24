<?php

namespace App\Filament\Resources\MediaServers\Pages;

use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Filament\Resources\MediaServers\Widgets\MediaServerBalance;
use App\Filament\Resources\MediaServers\Widgets\MediaServerHistoryChart;
use App\Filament\Resources\MediaServers\Widgets\RunningClasses;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListMediaServers extends ListRecords
{
    protected static string $resource = MediaServerResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('خادم جديد')];
    }

    protected function getHeaderWidgets(): array
    {
        return [MediaServerBalance::class];
    }

    protected function getFooterWidgets(): array
    {
        return [RunningClasses::class, MediaServerHistoryChart::class];
    }

    public function getFooterWidgetsColumns(): int | array
    {
        return 1;
    }
}
