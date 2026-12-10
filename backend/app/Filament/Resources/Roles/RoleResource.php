<?php

namespace App\Filament\Resources\Roles;

use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Models\Role;
use App\Services\Admin\StaffAccountService;
use App\Support\Admin\AdminAccessCatalog;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\EditAction;
use Filament\Forms\Components\CheckboxList;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Staff roles: which permissions each role holds. Super admin only. */
class RoleResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'roles.manage';

    protected static ?string $managePermission = 'roles.manage';

    protected static ?string $model = Role::class;

    protected static ?string $slug = 'roles';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedKey;

    protected static string | UnitEnum | null $navigationGroup = 'الأمان والإعدادات';

    protected static ?string $navigationLabel = 'الأدوار والصلاحيات';

    protected static ?string $modelLabel = 'دور';

    protected static ?string $pluralModelLabel = 'الأدوار';

    protected static ?int $navigationSort = 2;

    protected static bool $isGloballySearchable = false;

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->staff()->withCount(['users', 'permissions']);
    }

    public static function form(Schema $schema): Schema
    {
        $sections = [];
        foreach (AdminAccessCatalog::grouped(includeSuperOnly: false) as $group => $permissions) {
            $sections[] = CheckboxList::make('perm_' . md5($group))->label($group)->options($permissions)->columns(2)->bulkToggleable();
        }

        return $schema->components([
            Section::make('الدور')->columns(2)->columnSpanFull()->schema([
                TextInput::make('label')->label('الاسم المعروض')->required()->maxLength(80),
                TextInput::make('name')->label('المعرّف (بالإنجليزية)')->required()->maxLength(60)->alphaDash()
                    ->disabledOn('edit')->unique(table: 'roles', column: 'name', ignoreRecord: true),
                Textarea::make('description')->label('الوصف')->maxLength(300)->columnSpan(2),
                Toggle::make('requires_scope')->label('يتطلب تحديد ولايات (مثل المشرف الجهوي)'),
            ]),
            Section::make('الصلاحيات')
                ->description('صلاحيات الأدوار والإعدادات والحذف النهائي تبقى للمدير العام وحده ولا تظهر هنا.')
                ->columns(2)->columnSpanFull()->schema($sections),
        ]);
    }

    /** Spread the role's permission names over the grouped checkbox lists. */
    public static function fillPermissions(Role $role): array
    {
        $names = $role->permissions()->pluck('name')->all();
        $out = [];
        foreach (AdminAccessCatalog::grouped(includeSuperOnly: false) as $group => $permissions) {
            $out['perm_' . md5($group)] = array_values(array_intersect(array_keys($permissions), $names));
        }

        return $out;
    }

    /** @return list<string> */
    public static function collectPermissions(array $data): array
    {
        $out = [];
        foreach ($data as $key => $value) {
            if (str_starts_with((string) $key, 'perm_')) {
                $out = array_merge($out, (array) $value);
            }
        }

        return array_values(array_unique($out));
    }

    public static function table(Table $table): Table
    {
        return $table
            ->columns([
                TextColumn::make('label')->label('الدور')->weight('bold')->description(fn (Role $r) => $r->description)->wrap(),
                TextColumn::make('permissions_count')->label('الصلاحيات'),
                TextColumn::make('users_count')->label('الموظفون'),
                IconColumn::make('requires_scope')->label('بنطاق جغرافي')->boolean(),
            ])
            ->recordActions([
                EditAction::make(),
                Action::make('deleteRole')->label('حذف')->icon(Heroicon::OutlinedTrash)->color('danger')
                    ->requiresConfirmation()
                    ->visible(fn (Role $record) => $record->users_count === 0)
                    ->action(fn (Role $record) => RunsAdminActions::run(
                        fn () => app(StaffAccountService::class)->deleteRole($record, auth()->user()),
                        'تم حذف الدور.'
                    )),
            ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListRoles::route('/'),
            'create' => Pages\CreateRole::route('/create'),
            'edit' => Pages\EditRole::route('/{record}/edit'),
        ];
    }
}
