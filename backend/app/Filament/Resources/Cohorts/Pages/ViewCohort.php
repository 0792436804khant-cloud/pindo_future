<?php

namespace App\Filament\Resources\Cohorts\Pages;

use App\Filament\Concerns\ContentActions;
use App\Filament\Resources\Cohorts\CohortResource;
use App\Filament\Resources\Cohorts\FreeCohortActions;
use Filament\Resources\Pages\ViewRecord;

class ViewCohort extends ViewRecord
{
    protected static string $resource = CohortResource::class;

    protected function getHeaderActions(): array
    {
        return [...FreeCohortActions::all(), ContentActions::togglePublished('cohorts.manage', 'is_active', 'cohort')];
    }
}
