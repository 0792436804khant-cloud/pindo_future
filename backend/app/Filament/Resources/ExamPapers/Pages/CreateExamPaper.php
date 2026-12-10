<?php

namespace App\Filament\Resources\ExamPapers\Pages;

use App\Filament\Resources\ExamPapers\ExamPaperResource;
use App\Services\Admin\AuditLogger;
use Filament\Resources\Pages\CreateRecord;

class CreateExamPaper extends CreateRecord
{
    protected static string $resource = ExamPaperResource::class;

    protected function afterCreate(): void
    {
        app(AuditLogger::class)->log('exam.created', $this->record, after: $this->record->only(['title', 'cycle', 'year', 'subject']), permission: 'exams.manage');
    }
}
