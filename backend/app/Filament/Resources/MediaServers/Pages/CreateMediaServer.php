<?php

namespace App\Filament\Resources\MediaServers\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Models\MediaServer;
use App\Services\Admin\MediaServerAdminService;
use Filament\Notifications\Notification;
use Filament\Resources\Pages\CreateRecord;
use Illuminate\Database\Eloquent\Model;

class CreateMediaServer extends CreateRecord
{
    protected static string $resource = MediaServerResource::class;

    protected function handleRecordCreation(array $data): Model
    {
        return app(MediaServerAdminService::class)->create($data, AdminGate::user());
    }

    protected function getCreatedNotification(): ?Notification
    {
        /** @var MediaServer $server */
        $server = $this->getRecord();

        return $server->isFailing()
            ? Notification::make()->title('حُفظ الخادم لكنه لا يجيب')->body('لن تذهب إليه أي حصة حتى يجيب. ' . $server->last_error)->warning()->persistent()
            : Notification::make()->title('أُضيف الخادم وهو يعمل')->success();
    }

    protected function getRedirectUrl(): string
    {
        return MediaServerResource::getUrl('index');
    }
}
