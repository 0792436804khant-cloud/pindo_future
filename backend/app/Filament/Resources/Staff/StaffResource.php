<?php

namespace App\Filament\Resources\Staff;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\Role;
use App\Models\User;
use App\Services\Admin\TwoFactorService;
use App\Support\Admin\AcademicLevels;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\EditAction;
use Filament\Forms\Components\CheckboxList;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Validation\Rules\Unique;
use UnitEnum;

/** The administration team: accounts, roles, wilaya / level limits. Super admin only. */
class StaffResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'roles.manage';

    protected static ?string $managePermission = 'roles.manage';

    protected static ?string $model = User::class;

    protected static ?string $slug = 'staff';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedShieldCheck;

    protected static string | UnitEnum | null $navigationGroup = 'الأمان والإعدادات';

    protected static ?string $navigationLabel = 'فريق الإدارة';

    protected static ?string $modelLabel = 'موظف';

    protected static ?string $pluralModelLabel = 'فريق الإدارة';

    protected static ?int $navigationSort = 1;

    protected static bool $isGloballySearchable = false;

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->where('role', Role::STAFF)->with(['staffRoles', 'staffScope']);
    }

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الحساب')->columns(3)->columnSpanFull()->schema([
                TextInput::make('name')->label('الاسم')->required()->maxLength(120),
                TextInput::make('email')->label('البريد (للدخول)')->email()->required()->maxLength(190)
                    ->unique(table: 'users', column: 'email', ignoreRecord: true),
                TextInput::make('phone')->label('الهاتف')->tel()->maxLength(30),
            ]),
            Section::make('الأدوار')->columnSpanFull()->schema([
                CheckboxList::make('staff_roles')->hiddenLabel()->required()->columns(2)
                    ->options(fn () => Role::staff()->orderBy('id')->pluck('label', 'id'))
                    ->descriptions(fn () => Role::staff()->orderBy('id')->pluck('description', 'id')),
            ]),
            Section::make('النطاق (اختياري)')->description('اتركه فارغاً ليرى الموظف كل الولايات وكل المستويات.')->columns(2)->columnSpanFull()->schema([
                Select::make('scope_wilayas')->label('الولايات')->multiple()->searchable()->options(AdminFormat::wilayaOptions()),
                Select::make('scope_levels')->label('المستويات')->multiple()->options(AcademicLevels::options()),
            ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                TextColumn::make('name')->label('الاسم')->weight('bold')->description(fn (User $r) => $r->email)->searchable(),
                TextColumn::make('staffRoles.label')->label('الأدوار')->badge(),
                TextColumn::make('scope')->label('النطاق')
                    ->getStateUsing(function (User $r) {
                        $w = $r->staffScope?->wilayaCodes();
                        $l = $r->staffScope?->levels();
                        if (! $w && ! $l) {
                            return 'كل الولايات والمستويات';
                        }

                        return trim(($w ? count($w) . ' ولاية' : '') . ($l ? ' · ' . implode('، ', $l) : ''), ' ·');
                    }),
                IconColumn::make('two_factor')->label('التحقق بخطوتين')->boolean()->getStateUsing(fn (User $r) => $r->hasTwoFactorEnabled()),
                IconColumn::make('suspended')->label('مجمّد')->boolean()->getStateUsing(fn (User $r) => $r->isSuspended())->trueColor('danger')->falseColor('gray'),
                TextColumn::make('last_active_at')->label('آخر نشاط')->since()->placeholder('—'),
            ])
            ->recordActions([
                EditAction::make(),
                ActionGroup::make([
                    UserActions::suspend('roles.manage'),
                    UserActions::reactivate('roles.manage'),
                    self::resetTwoFactorAction(),
                    UserActions::resetPassword(),
                ]),
            ]);
    }

    public static function resetTwoFactorAction(): Action
    {
        return Action::make('resetTwoFactor')
            ->label('إعادة ضبط التحقق بخطوتين')
            ->icon(Heroicon::OutlinedKey)
            ->color('warning')
            ->visible(fn (User $record) => $record->hasTwoFactorEnabled() && static::allows('roles.manage'))
            ->modalDescription('عند الدخول القادم سيُطلب من الموظف ربط تطبيق المصادقة من جديد (مثلاً بعد ضياع الهاتف).')
            ->schema([UserActions::reasonField()])
            ->action(fn (User $record, array $data) => RunsAdminActions::run(
                fn () => app(TwoFactorService::class)->reset($record, static::staff(), $data['reason']),
                'تمت إعادة ضبط التحقق بخطوتين.'
            ));
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListStaff::route('/'),
            'create' => Pages\CreateStaff::route('/create'),
            'edit' => Pages\EditStaff::route('/{record}/edit'),
        ];
    }
}
