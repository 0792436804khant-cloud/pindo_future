<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use App\Filament\Concerns\RunsAdminActions;
use App\Services\Admin\PlatformSettings;
use App\Services\Payments\PlatformAccount;
use App\Support\PostalAccount;
use BackedEnum;
use Closure;
use Filament\Actions\Action;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Components\Utilities\Get;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

/** Commission rates, approval thresholds and live-ops alert limits, changeable without a deploy. */
class PlatformSettingsPage extends Page
{
    protected string $view = 'filament.pages.form-page';

    protected static ?string $slug = 'settings';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedCog6Tooth;

    protected static string | UnitEnum | null $navigationGroup = 'الأمان والإعدادات';

    protected static ?string $navigationLabel = 'إعدادات المنصة';

    protected static ?string $title = 'إعدادات المنصة';

    protected static ?int $navigationSort = 4;

    /** @var array<string, mixed> */
    public ?array $data = [];

    private const SECTIONS = [
        'العمولات' => ['commission.live_rate', 'commission.library_rate', 'commission.course_rate'],
        'المالية' => ['payouts.dual_approval_threshold', 'payments.review_eta_hours'],
        'تنبيهات البث المباشر' => ['live.not_started_grace_minutes', 'live.low_attendance_percent', 'live.low_attendance_after_minutes', 'live.servers_near_full_percent'],
        'قياس جودة البث' => ['live.quality_telemetry'],
        'التسجيلات' => ['recordings.retention_months', 'live.device_recording'],
        'الأمان' => ['security.session_idle_minutes'],
    ];

    public static function canAccess(): bool
    {
        return AdminGate::allows('settings.manage');
    }

    public function mount(): void
    {
        $settings = app(PlatformSettings::class);
        $state = [];
        foreach (PlatformSettings::DEFINITIONS as $key => [, , $type]) {
            if ($type === 'account') {
                continue;
            }
            $value = $settings->get($key);
            $state[self::field($key)] = $type === 'rate' ? round((float) $value * 100, 2) : $value;
        }
        $this->form->fill($state);
    }

    public function form(Schema $schema): Schema
    {
        $sections = [
            Section::make('حساب استقبال الدفع')->columns(3)
                ->description('يظهر لكل تلميذ في صفحة الدفع. التغيير من الزر أعلى الصفحة.')
                ->schema(fn () => [
                    TextEntry::make('account_rip')->label('RIP (بريدي موب)')->copyable()->copyableState(fn () => app(PlatformAccount::class)->rip())->weight('bold')
                        ->state(fn () => "\u{2066}" . app(PlatformAccount::class)->current()['rip_formatted'] . "\u{2069}"),
                    TextEntry::make('account_ccp')->label('CCP ومفتاحه')->weight('bold')
                        ->state(function () {
                            $account = app(PlatformAccount::class)->current();

                            return "\u{2066}{$account['ccp_number']}  Clé {$account['ccp_key']}\u{2069}";
                        }),
                    TextEntry::make('account_holder')->label('باسم')->state(fn () => app(PlatformAccount::class)->current()['holder_name']),
                ]),
        ];
        foreach (self::SECTIONS as $title => $keys) {
            $sections[] = Section::make($title)->columns(3)->schema(array_map(function (string $key) {
                [$default, $label, $type] = PlatformSettings::DEFINITIONS[$key];
                if ($type === 'switch') {
                    return Toggle::make(self::field($key))->label($label)
                        ->helperText('شغّله قبل حصة التجربة وأوقفه بعدها. يسجّل سرعة الاتصال وجودة الصورة فقط، وتُحذف القياسات بعد 30 يومًا.');
                }
                $input = TextInput::make(self::field($key))->label($label)->numeric()->required();

                return match ($type) {
                    'rate' => $input->suffix('%')->minValue(0)->maxValue(60)->step(0.5)->helperText('الافتراضي ' . ($default * 100) . '%. يطبَّق على الاشتراكات الجديدة فقط.'),
                    'amount' => $input->suffix('دج')->minValue(0)->maxValue(10000000)->helperText('الافتراضي ' . number_format($default) . ' دج'),
                    'percent' => $input->suffix('%')->minValue(0)->maxValue(100)->integer(),
                    'months' => $input->suffix('شهر')->minValue(0)->maxValue(60)->integer()->helperText('0 = تبقى التسجيلات دائمًا (الافتراضي). مثلًا 12 = تُحذف التسجيلات الأقدم من سنة، ويُنبَّه الأستاذ قبل الحذف بـ 7 أيام.'),
                    'hours' => $input->suffix('ساعة')->minValue(1)->maxValue(168)->integer()->helperText('الافتراضي ' . $default . ' ساعة. تظهر للتلميذ بعد إرسال الوصل.'),
                    default => $input->suffix('دقيقة')->minValue(1)->maxValue(240)->integer()->helperText('الافتراضي ' . $default),
                };
            }, $keys));
        }

        return $schema->components($sections)->statePath('data');
    }

    protected function getHeaderActions(): array
    {
        return [
            Action::make('save')->label('حفظ')->icon(Heroicon::OutlinedCheck)->action('save'),
            $this->changeAccountAction(),
        ];
    }

    /** All the money goes to this account: the password is asked again and every owner is told. */
    private function changeAccountAction(): Action
    {
        return Action::make('changeAccount')
            ->label('تغيير حساب استقبال الدفع')
            ->icon(Heroicon::OutlinedBanknotes)
            ->color('danger')
            ->modalDescription('كل الدفعات الجديدة ستذهب إلى الحساب الذي تكتبه هنا. يصل إشعار بهذا التغيير لكل المديرين.')
            ->fillForm(fn () => ['ccp_key' => app(PlatformAccount::class)->current()['ccp_key'], 'holder' => app(PlatformAccount::class)->current()['holder_name']])
            ->schema([
                TextInput::make('rip')->label('رقم RIP الجديد (20 رقماً)')->required()->maxLength(40)->extraInputAttributes(['dir' => 'ltr'])
                    ->rule(fn () => function (string $attribute, mixed $value, Closure $fail) {
                        $account = PostalAccount::parse((string) $value);
                        if (! $account || strlen($account->number) !== 20 || ! $account->keyMatches) {
                            $fail('رقم RIP غير صحيح: يوجد رقم ناقص أو خاطئ. انسخه من بريدي موب كما هو.');
                        }
                    }),
                TextInput::make('rip_again')->label('أعد كتابة رقم RIP')->required()->maxLength(40)->extraInputAttributes(['dir' => 'ltr'])
                    ->rule(fn (Get $get) => function (string $attribute, mixed $value, Closure $fail) use ($get) {
                        if (PostalAccount::digits((string) $value) !== PostalAccount::digits((string) $get('rip'))) {
                            $fail('الرقمان مختلفان.');
                        }
                    }),
                TextInput::make('ccp_key')->label('مفتاح CCP (رقمان)')->required()->regex('/^[0-9]{2}$/')->validationMessages(['regex' => 'مفتاح CCP رقمان.']),
                TextInput::make('holder')->label('اسم صاحب الحساب كما يظهر للتلميذ')->required()->maxLength(120),
                TextInput::make('password')->label('كلمة سر حسابك')->password()->required()->currentPassword()
                    ->validationMessages(['current_password' => 'كلمة السر غير صحيحة.']),
            ])
            ->action(fn (array $data) => RunsAdminActions::run(
                fn () => app(PlatformAccount::class)->change($data['rip'], $data['ccp_key'], $data['holder'], AdminGate::user()),
                'تم تغيير حساب استقبال الدفع.'
            ));
    }

    public function save(): void
    {
        abort_unless(static::canAccess(), 403);
        $state = $this->form->getState();
        $settings = app(PlatformSettings::class);
        foreach (PlatformSettings::DEFINITIONS as $key => [, , $type]) {
            $value = $state[self::field($key)] ?? null;
            if ($type === 'account' || $value === null || $value === '') {
                continue;
            }
            $settings->set($key, match ($type) {
                'rate' => round((float) $value / 100, 4),
                'amount' => (float) $value,
                default => (int) $value,
            }, AdminGate::user());
        }
        Notification::make()->title('تم حفظ الإعدادات')->success()->send();
    }

    private static function field(string $key): string
    {
        return str_replace('.', '__', $key);
    }
}
