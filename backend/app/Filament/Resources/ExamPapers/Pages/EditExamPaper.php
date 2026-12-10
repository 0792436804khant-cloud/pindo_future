<?php

namespace App\Filament\Resources\ExamPapers\Pages;

use App\Filament\Resources\ExamPapers\ExamPaperResource;
use App\Services\Admin\AuditLogger;
use Filament\Resources\Pages\EditRecord;

class EditExamPaper extends EditRecord
{
    protected static string $resource = ExamPaperResource::class;

    private array $original = [];

    protected function beforeSave(): void
    {
        $this->original = $this->record->getOriginal();
    }

    protected function afterSave(): void
    {
        [$before, $after] = AuditLogger::diff($this->original, $this->record->getChanges());
        if ($after !== []) {
            app(AuditLogger::class)->log('exam.updated', $this->record, $before, $after, permission: 'exams.manage');
        }
    }
}
