<?php

namespace App\Filament\Resources\Teachers\Pages;

use App\Filament\Resources\Teachers\TeacherResource;
use Filament\Resources\Pages\ListRecords;
use Filament\Schemas\Components\Tabs\Tab;
use Illuminate\Database\Eloquent\Builder;

class ListTeachers extends ListRecords
{
    protected static string $resource = TeacherResource::class;

    public function getTabs(): array
    {
        return [
            'pending' => Tab::make('بانتظار التوثيق')
                ->modifyQueryUsing(fn (Builder $query) => $query->where('verification_status', 'pending'))
                ->badge(fn () => TeacherResource::getEloquentQuery()->where('verification_status', 'pending')->count()),
            'unverified' => Tab::make('لم يكملوا التوثيق')
                ->modifyQueryUsing(fn (Builder $query) => $query->where(fn (Builder $q) => $q->where('verification_status', 'unverified')->orWhereNull('verification_status'))),
            'verified' => Tab::make('موثّقون')->modifyQueryUsing(fn (Builder $query) => $query->where('verification_status', 'verified')),
            'rejected' => Tab::make('مرفوضون')->modifyQueryUsing(fn (Builder $query) => $query->where('verification_status', 'rejected')),
            'all' => Tab::make('الكل'),
        ];
    }

    public function getDefaultActiveTab(): string | int | null
    {
        return 'pending';
    }
}
