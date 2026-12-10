<?php

namespace App\Filament\Resources\Staff\Pages;

use App\Filament\Resources\Staff\StaffResource;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\StaffAccountService;
use Filament\Notifications\Notification;
use Filament\Resources\Pages\CreateRecord;
use Filament\Support\Exceptions\Halt;
use Illuminate\Database\Eloquent\Model;

class CreateStaff extends CreateRecord
{
    protected static string $resource = StaffResource::class;

    protected function handleRecordCreation(array $data): Model
    {
        try {
            $result = app(StaffAccountService::class)->create($data, auth()->user());
        } catch (AdminActionException $e) {
            Notification::make()->title($e->getMessage())->danger()->send();
            throw new Halt;
        }

        Notification::make()
            ->title('تم إنشاء حساب الموظف')
            ->body("كلمة السر المؤقتة: {$result['password']}\nأبلغها له بطريقة آمنة؛ سيُطلب منه ربط تطبيق المصادقة عند أول دخول إلى /control.")
            ->success()
            ->persistent()
            ->send();

        return $result['user'];
    }

    protected function getCreatedNotification(): ?Notification
    {
        return null;
    }
}
