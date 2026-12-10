<?php

namespace App\Filament\Resources\Students\Pages;

use App\Filament\Concerns\UserActions;
use App\Filament\Resources\Students\StudentResource;
use Filament\Actions\ActionGroup;
use Filament\Resources\Pages\ViewRecord;

class ViewStudent extends ViewRecord
{
    protected static string $resource = StudentResource::class;

    protected function getHeaderActions(): array
    {
        return [
            StudentResource::extendAction(),
            StudentResource::linkParentAction(),
            ActionGroup::make(UserActions::all())->label('الحساب')->button(),
        ];
    }
}
