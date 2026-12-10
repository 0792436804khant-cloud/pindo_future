<?php

namespace App\Filament\Resources\AuditLogs\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\AuditLogs\AuditLogResource;
use Filament\Actions\Action;
use Filament\Resources\Pages\ListRecords;
use Filament\Support\Icons\Heroicon;

class ListAuditLogs extends ListRecords
{
    protected static string $resource = AuditLogResource::class;

    protected function getHeaderActions(): array
    {
        return [
            Action::make('export')->label('تصدير CSV')->icon(Heroicon::OutlinedArrowDownTray)->color('gray')
                ->visible(fn () => AdminGate::allows('audit.view'))
                ->url(fn () => route('control.exports', ['type' => 'audit']), shouldOpenInNewTab: true),
        ];
    }
}
