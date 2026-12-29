<?php

namespace App\Filament\Resources\Teachers\Pages;

use App\Filament\Concerns\UserActions;
use App\Filament\Resources\Teachers\TeacherResource;
use Filament\Actions\ActionGroup;
use Filament\Resources\Pages\ViewRecord;

class ViewTeacher extends ViewRecord
{
    protected static string $resource = TeacherResource::class;

    protected function getHeaderActions(): array
    {
        return [
            TeacherResource::approveAction(),
            TeacherResource::rejectAction(),
            UserActions::sendMessage(),
            TeacherResource::recordVisitAction(),
            TeacherResource::setCommuneAction(),
            ActionGroup::make(UserActions::all('teachers.suspend', withMessage: false))->label('الحساب')->button(),
        ];
    }
}
