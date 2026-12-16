<?php

namespace App\Filament\Resources\Institutions\Pages;

use App\Filament\Resources\Institutions\InstitutionResource;
use App\Models\Institution;
use Filament\Resources\Pages\ListRecords;
use Filament\Schemas\Components\Tabs\Tab;
use Illuminate\Database\Eloquent\Builder;

class ListInstitutions extends ListRecords
{
    protected static string $resource = InstitutionResource::class;

    public function getTabs(): array
    {
        return [
            'pending' => Tab::make('بانتظار المراجعة')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('status', Institution::STATUS_PENDING))
                ->badge(fn () => Institution::where('status', Institution::STATUS_PENDING)->count()),
            'approved' => Tab::make('مقبولة')->modifyQueryUsing(fn (Builder $query) => $query->where('status', Institution::STATUS_APPROVED)),
            'rejected' => Tab::make('مرفوضة')->modifyQueryUsing(fn (Builder $query) => $query->where('status', Institution::STATUS_REJECTED)),
            'suspended' => Tab::make('معلّقة')->modifyQueryUsing(fn (Builder $query) => $query->where('status', Institution::STATUS_SUSPENDED)),
            'all' => Tab::make('الكل'),
        ];
    }

    public function getDefaultActiveTab(): string | int | null
    {
        return 'pending';
    }
}
