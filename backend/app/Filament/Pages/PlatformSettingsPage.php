<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\PlatformSettings;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Notifications\Notification;
use Filament\Pages\Page;
use Filament\Schemas\Components\Section;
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
            $value = $settings->get($key);
            $state[self::field($key)] = $type === 'rate' ? round((float) $value * 100, 2) : $value;
        }
        $this->form->fill($state);
    }

    public function form(Schema $schema): Schema
    {
        $sections = [];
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
        return [Action::make('save')->label('حفظ')->icon(Heroicon::OutlinedCheck)->action('save')];
    }

    public function save(): void
    {
        abort_unless(static::canAccess(), 403);
        $state = $this->form->getState();
        $settings = app(PlatformSettings::class);
        foreach (PlatformSettings::DEFINITIONS as $key => [, , $type]) {
            $value = $state[self::field($key)] ?? null;
            if ($value === null || $value === '') {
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
