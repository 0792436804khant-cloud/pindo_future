<?php

namespace App\Filament\Resources\Cohorts\Pages;

use App\Filament\Resources\Cohorts\CohortResource;
use App\Models\CohortFreeAgreement;
use Filament\Resources\Pages\ListRecords;
use Filament\Schemas\Components\Tabs\Tab;
use Illuminate\Database\Eloquent\Builder;

class ListCohorts extends ListRecords
{
    protected static string $resource = CohortResource::class;

    public function getTabs(): array
    {
        $free = fn (array $statuses) => fn (Builder $query) => $query->whereIn('free_status', $statuses);

        return [
            'all' => Tab::make('الكل'),
            'free_waiting' => Tab::make('مجانية تنتظر قرارك')
                ->modifyQueryUsing($free([CohortFreeAgreement::PENDING]))
                ->badge(fn () => CohortResource::freeWaiting() ?: null)->badgeColor('warning'),
            'free_terms' => Tab::make('شروط لم تُقبل بعد')->modifyQueryUsing($free([CohortFreeAgreement::TERMS])),
            'free_open' => Tab::make('مجانية مفتوحة')->modifyQueryUsing($free([CohortFreeAgreement::APPROVED])),
            'free_rejected' => Tab::make('مجانية مرفوضة')->modifyQueryUsing($free([CohortFreeAgreement::REJECTED])),
        ];
    }
}
