<?php

namespace App\Filament\Resources\Roles\Pages;

use App\Filament\Resources\Roles\RoleResource;
use App\Services\Admin\StaffAccountService;
use Filament\Resources\Pages\EditRecord;
use Illuminate\Database\Eloquent\Model;

class EditRole extends EditRecord
{
    protected static string $resource = RoleResource::class;

    protected function mutateFormDataBeforeFill(array $data): array
    {
        return $data + RoleResource::fillPermissions($this->getRecord());
    }

    protected function handleRecordUpdate(Model $record, array $data): Model
    {
        return app(StaffAccountService::class)->saveRole($record, $data, RoleResource::collectPermissions($data), auth()->user());
    }
}
