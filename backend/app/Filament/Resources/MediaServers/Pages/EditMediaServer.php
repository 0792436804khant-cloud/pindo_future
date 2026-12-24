<?php

namespace App\Filament\Resources\MediaServers\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\MediaServerAdminService;
use Filament\Notifications\Notification;
use Filament\Resources\Pages\EditRecord;
use Filament\Support\Exceptions\Halt;
use Illuminate\Database\Eloquent\Model;

class EditMediaServer extends EditRecord
{
    protected static string $resource = MediaServerResource::class;

    protected function mutateFormDataBeforeFill(array $data): array
    {
        unset($data['api_secret']); // Never sent back to the browser.

        return $data;
    }

    protected function handleRecordUpdate(Model $record, array $data): Model
    {
        try {
            return app(MediaServerAdminService::class)->update($record, $data, AdminGate::user());
        } catch (AdminActionException $e) {
            Notification::make()->title($e->getMessage())->danger()->send();
            throw new Halt;
        }
    }
}
