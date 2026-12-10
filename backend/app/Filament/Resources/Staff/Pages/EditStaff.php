<?php

namespace App\Filament\Resources\Staff\Pages;

use App\Filament\Resources\Staff\StaffResource;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\StaffAccountService;
use Filament\Notifications\Notification;
use Filament\Resources\Pages\EditRecord;
use Filament\Support\Exceptions\Halt;
use Illuminate\Database\Eloquent\Model;

class EditStaff extends EditRecord
{
    protected static string $resource = StaffResource::class;

    protected function mutateFormDataBeforeFill(array $data): array
    {
        $record = $this->getRecord();
        $data['staff_roles'] = $record->staffRoles()->pluck('roles.id')->all();
        $data['scope_wilayas'] = $record->staffScope?->wilayas ?? [];
        $data['scope_levels'] = $record->staffScope?->academic_levels ?? [];

        return $data;
    }

    protected function handleRecordUpdate(Model $record, array $data): Model
    {
        try {
            return app(StaffAccountService::class)->update($record, $data, auth()->user());
        } catch (AdminActionException $e) {
            Notification::make()->title($e->getMessage())->danger()->send();
            throw new Halt;
        }
    }
}
