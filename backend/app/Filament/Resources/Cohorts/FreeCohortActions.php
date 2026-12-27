<?php

namespace App\Filament\Resources\Cohorts;

use App\Filament\Concerns\AdminGate;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\CohortFreeAgreement;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Cohorts\FreeCohortService;
use Filament\Actions\Action;
use Filament\Forms\Components\DatePicker;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Support\Icons\Heroicon;

/** The administration's answers to a cohort that is free: open it, ask for terms, or refuse. */
final class FreeCohortActions
{
    private const PERMISSION = 'cohorts.manage';

    /** @return list<Action> */
    public static function all(): array
    {
        $undecided = [CohortFreeAgreement::PENDING, CohortFreeAgreement::TERMS, CohortFreeAgreement::REJECTED];

        return [
            Action::make('approveFree')
                ->label('الموافقة على المجانية')
                ->icon(Heroicon::OutlinedCheckCircle)
                ->color('success')
                ->visible(fn (?StudyCohort $record) => self::shows($record, $undecided))
                ->requiresConfirmation()
                ->modalDescription('يظهر الفوج للتلاميذ مباشرة، ويرسلون طلبات الدخول إلى صاحبه. لا يُطلب من التلميذ أي دفع.')
                ->action(fn (StudyCohort $record) => self::run(fn (FreeCohortService $free, User $me) => $free->approve($record, $me), 'فُتح الفوج المجاني، ووصلت رسالة إلى صاحبه.')),
            Action::make('proposeFreeTerms')
                ->label('اقتراح شروط')
                ->icon(Heroicon::OutlinedDocumentText)
                ->color('warning')
                ->visible(fn (?StudyCohort $record) => self::shows($record, $undecided))
                ->modalDescription('يُفتح الفوج فقط بعد أن يقبل صاحبه هذه الشروط من التطبيق. يكفي شرط واحد.')
                ->fillForm(fn (StudyCohort $record) => $record->freeAgreement?->only(['terms', 'max_students', 'until']) ?? [])
                ->schema([
                    Textarea::make('terms')->label('الشروط (تصل إلى صاحب الفوج كما هي)')->rows(4)->maxLength(2000),
                    TextInput::make('max_students')->label('أقصى عدد للتلاميذ المجانيين')->numeric()->integer()->minValue(1)->maxValue(5000),
                    DatePicker::make('until')->label('مجاني إلى غاية')->minDate(today()->addDay()),
                ])
                ->action(fn (StudyCohort $record, array $data) => self::run(fn (FreeCohortService $free, User $me) => $free->proposeTerms($record, $data, $me), 'أُرسلت الشروط إلى صاحب الفوج.')),
            Action::make('rejectFree')
                ->label(fn (?StudyCohort $record) => $record?->free_status === CohortFreeAgreement::APPROVED ? 'إيقاف المجانية' : 'رفض المجانية')
                ->icon(Heroicon::OutlinedXCircle)
                ->color('danger')
                ->visible(fn (?StudyCohort $record) => self::shows($record, [CohortFreeAgreement::PENDING, CohortFreeAgreement::TERMS, CohortFreeAgreement::APPROVED]))
                ->modalDescription('لا يدخل تلاميذ جدد. من دخل من قبل يبقى في الفوج.')
                ->schema([UserActions::reasonField('السبب الذي سيصل إلى صاحب الفوج')])
                ->action(fn (StudyCohort $record, array $data) => self::run(fn (FreeCohortService $free, User $me) => $free->reject($record, $data['reason'], $me), 'تم، ووصل السبب إلى صاحب الفوج.')),
        ];
    }

    /** @param list<string> $statuses */
    private static function shows(?StudyCohort $record, array $statuses): bool
    {
        return $record !== null && in_array($record->free_status, $statuses, true) && AdminGate::allows(self::PERMISSION);
    }

    private static function run(callable $action, string $success): bool
    {
        /** @var User $me */
        $me = auth()->user();

        return RunsAdminActions::run(fn () => $action(app(FreeCohortService::class), $me), $success);
    }
}
