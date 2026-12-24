<?php

namespace App\Filament\Resources\MediaServers;

use App\Filament\Concerns\AdminGate;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Models\MediaServer;
use App\Services\Admin\MediaServerAdminService;
use App\Services\Streaming\MediaServerAllocator;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\EditAction;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use UnitEnum;

/** Our LiveKit servers. Classes are spread over them by the system; nobody chooses. */
class MediaServerResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'settings.manage';

    protected static ?string $managePermission = 'settings.manage';

    protected static ?string $model = MediaServer::class;

    protected static ?string $slug = 'media-servers';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedServerStack;

    protected static string | UnitEnum | null $navigationGroup = 'العمليات';

    protected static ?string $navigationLabel = 'خوادم البث';

    protected static ?string $modelLabel = 'خادم بث';

    protected static ?string $pluralModelLabel = 'خوادم البث';

    protected static ?int $navigationSort = 2;

    protected static bool $isGloballySearchable = false;

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الخادم')->columns(2)->columnSpanFull()->schema([
                TextInput::make('name')->label('الاسم')->placeholder('الخادم 1')->required()->maxLength(80),
                TextInput::make('capacity')->label('عدد الأماكن (تلاميذ في نفس الوقت)')->integer()->required()->minValue(1)->maxValue(5000),
                TextInput::make('url')->label('العنوان')->placeholder('wss://live1.pindofuture.com')->required()->maxLength(190)
                    ->regex('#^wss://[A-Za-z0-9.-]+(:\d+)?/?$#')->unique(ignoreRecord: true)->extraInputAttributes(['dir' => 'ltr']),
                TextInput::make('api_key')->label('مفتاح API')->required()->maxLength(120)
                    ->unique(ignoreRecord: true)->extraInputAttributes(['dir' => 'ltr', 'autocomplete' => 'off']),
                TextInput::make('api_secret')->label('المفتاح السري')->password()->minLength(32)->maxLength(200)
                    ->required(fn (string $operation) => $operation === 'create')
                    ->helperText(fn (string $operation) => $operation === 'edit' ? 'اتركه فارغاً ليبقى كما هو.' : 'يُحفظ مشفّراً ولا يظهر بعد الحفظ.')
                    ->extraInputAttributes(['dir' => 'ltr', 'autocomplete' => 'new-password']),
            ]),
            Section::make('الاستعمال')->columns(2)->columnSpanFull()->schema([
                Toggle::make('is_enabled')->label('يستقبل حصصاً جديدة')->default(true),
                Toggle::make('supports_recording')->label('مثبّت عليه برنامج التسجيل')->default(false)
                    ->helperText('بدونه تُسجَّل الحصص على جهاز الأستاذ.'),
            ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('id')
            ->poll('15s')
            ->columns([
                TextColumn::make('name')->label('الخادم')->weight('bold')->description(fn (MediaServer $r) => $r->url),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->getStateUsing(fn (MediaServer $r) => $r->status())
                    ->formatStateUsing(fn (string $state) => [
                        MediaServer::STATUS_WORKING => 'يعمل',
                        MediaServer::STATUS_FAILING => 'لا يجيب',
                        MediaServer::STATUS_DOWN => 'متوقف',
                        MediaServer::STATUS_DISABLED => 'موقوف منك',
                    ][$state] ?? $state)
                    ->color(fn (string $state) => match ($state) {
                        MediaServer::STATUS_WORKING => 'success',
                        MediaServer::STATUS_FAILING => 'warning',
                        MediaServer::STATUS_DOWN => 'danger',
                        default => 'gray',
                    }),
                TextColumn::make('reserved')->label('الأماكن المحجوزة')
                    ->getStateUsing(fn (MediaServer $r) => (app(MediaServerAllocator::class)->load()[$r->id] ?? 0) . ' من ' . $r->capacity),
                TextColumn::make('participants_count')->label('متصلون الآن'),
                TextColumn::make('checked_at')->label('آخر فحص')->since()->placeholder('—'),
            ])
            ->recordActions([
                Action::make('test')->label('فحص الآن')->icon(Heroicon::OutlinedSignal)->color('info')
                    ->action(fn (MediaServer $record) => RunsAdminActions::run(
                        fn () => app(MediaServerAdminService::class)->test($record), 'الخادم يعمل.')),
                Action::make('toggle')
                    ->label(fn (MediaServer $r) => $r->is_enabled ? 'إيقاف' : 'تفعيل')
                    ->icon(fn (MediaServer $r) => $r->is_enabled ? Heroicon::OutlinedPauseCircle : Heroicon::OutlinedPlayCircle)
                    ->color(fn (MediaServer $r) => $r->is_enabled ? 'warning' : 'success')
                    ->requiresConfirmation()
                    ->modalDescription(fn (MediaServer $r) => $r->is_enabled
                        ? 'لن يستقبل حصصاً جديدة. الحصص الجارية عليه تكمل عادياً.'
                        : 'سيستقبل الحصص الجديدة من جديد.')
                    ->action(fn (MediaServer $record) => RunsAdminActions::run(
                        fn () => app(MediaServerAdminService::class)->setEnabled($record, ! $record->is_enabled, AdminGate::user()), 'تم الحفظ.')),
                EditAction::make(),
            ])
            ->emptyStateHeading('لا يوجد خادم خاص بعد')
            ->emptyStateDescription('الحصص تعمل على الخادم الحالي. عندما تضيف خوادمك، يوزّع النظام الحصص عليها وحده.')
            ->emptyStateIcon(Heroicon::OutlinedServerStack);
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListMediaServers::route('/'),
            'create' => Pages\CreateMediaServer::route('/create'),
            'edit' => Pages\EditMediaServer::route('/{record}/edit'),
        ];
    }
}
