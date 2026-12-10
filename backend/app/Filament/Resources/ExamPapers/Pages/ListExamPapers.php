<?php

namespace App\Filament\Resources\ExamPapers\Pages;

use App\Filament\Resources\ExamPapers\ExamPaperResource;
use Filament\Actions\CreateAction;
use Filament\Resources\Pages\ListRecords;

class ListExamPapers extends ListRecords
{
    protected static string $resource = ExamPaperResource::class;

    protected function getHeaderActions(): array
    {
        return [CreateAction::make()->label('موضوع جديد')];
    }
}
