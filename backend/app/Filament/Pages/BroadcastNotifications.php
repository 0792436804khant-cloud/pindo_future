<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\AdminGate;
use App\Filament\Concerns\UserActions;
use App\Models\StudyCohort;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\BroadcastService;
use App\Support\Admin\AcademicLevels;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Forms\Components\CheckboxList;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Components\Text;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

/** Send an announcement (in-app + push) to students, teachers or parents, filtered by wilaya, level or cohort. */
class BroadcastNotifications extends Page
{
    protected string $view = 'filament.pages.form-page';

    protected static ?string $slug = 'broadcast';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedMegaphone;

    protected static string | UnitEnum | null $navigationGroup = 'العمليات';

    protected static ?string $navigationLabel = 'إرسال إشعار';

    protected static ?string $title = 'إرسال إشعار جماعي';

    protected static ?int $navigationSort = 4;

    /** @var array<string, mixed> */
    public ?array $data = [];

    public static function canAccess(): bool
    {
        return AdminGate::allows('notifications.send');
    }

    public function mount(): void
    {
        $this->form->fill(['roles' => ['student']]);
    }

    public function form(Schema $schema): Schema
    {
        return $schema->statePath('data')->components([
            Section::make('الجمهور')->columns(2)->schema([
                CheckboxList::make('roles')->label('الفئة')->required()->live()
                    ->options(['student' => 'التلاميذ', 'teacher' => 'الأساتذة', 'parent' => 'الأولياء'])->columns(3)->columnSpan(2),
                Select::make('wilayas')->label('الولايات (فارغ = الكل)')->multiple()->searchable()->live()->options(AdminFormat::wilayaOptions()),
                Select::make('levels')->label('المستويات (فارغ = الكل)')->multiple()->live()->options(AcademicLevels::options()),
                Select::make('cohort_id')->label('فوج محدد (اختياري)')->searchable()->live()->columnSpan(2)
                    ->getSearchResultsUsing(fn (string $search) => StudyCohort::where('name', 'like', "%{$search}%")->limit(30)->pluck('name', 'id'))
                    ->getOptionLabelUsing(fn ($value) => StudyCohort::find($value)?->name),
                Text::make(fn () => 'عدد المستلمين: ' . number_format($this->recipientCount()))->columnSpan(2),
            ]),
            Section::make('الرسالة')->schema([
                TextInput::make('title')->label('العنوان')->required()->minLength(3)->maxLength(80),
                Textarea::make('body')->label('النص')->required()->minLength(5)->maxLength(500)->rows(4),
            ]),
        ]);
    }

    public function recipientCount(): int
    {
        try {
            return app(BroadcastService::class)->count($this->audience(), AdminGate::user());
        } catch (\Throwable) {
            return 0;
        }
    }

    protected function getHeaderActions(): array
    {
        return [
            UserActions::newMessage()->label('رسالة لأشخاص بالاسم')->color('gray'),
            Action::make('send')->label('إرسال')->icon(Heroicon::OutlinedPaperAirplane)
                ->requiresConfirmation()
                ->modalHeading('تأكيد الإرسال')
                ->modalDescription(fn () => 'سيصل الإشعار إلى ' . number_format($this->recipientCount()) . ' مستخدم ولا يمكن التراجع عنه.')
                ->action('send'),
        ];
    }

    public function send(): void
    {
        abort_unless(static::canAccess(), 403);
        $state = $this->form->getState();
        try {
            $n = app(BroadcastService::class)->send($this->audience(), $state['title'], $state['body'], AdminGate::user());
        } catch (AdminActionException $e) {
            Notification::make()->title($e->getMessage())->danger()->send();

            return;
        }
        Notification::make()->title('أُرسل الإشعار إلى ' . number_format($n) . ' مستخدم')->success()->send();
        $this->form->fill(['roles' => ['student']]);
    }

    private function audience(): array
    {
        return [
            'roles' => array_values((array) ($this->data['roles'] ?? [])),
            'wilayas' => array_values((array) ($this->data['wilayas'] ?? [])),
            'levels' => array_values((array) ($this->data['levels'] ?? [])),
            'cohort_id' => $this->data['cohort_id'] ?? null,
        ];
    }
}
