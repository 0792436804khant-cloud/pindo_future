<?php

namespace App\Filament\Resources\AuditLogs;

use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\AdminAuditLog;
use App\Models\User;
use App\Support\Admin\AdminAccessCatalog;
use BackedEnum;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\DatePicker;
use Filament\Infolists\Components\KeyValueEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\Filter;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Read-only, append-only record of every administrative action. */
class AuditLogResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'audit.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = AdminAuditLog::class;

    protected static ?string $slug = 'audit-log';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedClipboardDocumentList;

    protected static string | UnitEnum | null $navigationGroup = 'الأمان والإعدادات';

    protected static ?string $navigationLabel = 'سجل التدقيق';

    protected static ?string $modelLabel = 'إجراء';

    protected static ?string $pluralModelLabel = 'سجل التدقيق';

    protected static ?int $navigationSort = 3;

    protected static bool $isGloballySearchable = false;

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('id', 'desc')
            ->columns([
                TextColumn::make('created_at')->label('الوقت')->dateTime('Y-m-d H:i:s')->sortable(),
                TextColumn::make('actor_name')->label('المنفّذ')->placeholder('النظام')->searchable()
                    ->description(fn (AdminAuditLog $r) => $r->actor_role),
                TextColumn::make('action')->label('الإجراء')->badge()->searchable()
                    ->color(fn (string $state) => match (true) {
                        str_contains($state, 'rejected'), str_contains($state, 'suspended'), str_contains($state, 'deleted'), str_contains($state, 'terminated'), str_contains($state, 'failed') => 'danger',
                        str_contains($state, 'approved'), str_contains($state, 'reactivated') => 'success',
                        str_starts_with($state, 'security.') => 'warning',
                        default => 'gray',
                    }),
                TextColumn::make('subject_label')->label('على')->placeholder('—')->limit(30)
                    ->description(fn (AdminAuditLog $r) => $r->subject_type ? "{$r->subject_type} #{$r->subject_id}" : null),
                TextColumn::make('reason')->label('السبب')->limit(40)->placeholder('—')->wrap(),
                TextColumn::make('ip')->label('IP')->toggleable(isToggledHiddenByDefault: true),
                TextColumn::make('channel')->label('القناة')->badge()->color('gray')->toggleable(),
            ])
            ->filters([
                SelectFilter::make('actor_id')->label('المنفّذ')->searchable()
                    ->options(fn () => User::whereIn('role', ['admin', 'staff'])->pluck('name', 'id')),
                SelectFilter::make('permission')->label('الصلاحية')
                    ->options(fn () => array_combine(array_keys(AdminAccessCatalog::PERMISSIONS), array_map(fn ($p) => $p[1], AdminAccessCatalog::PERMISSIONS))),
                SelectFilter::make('subject_type')->label('النوع')
                    ->options(['User' => 'مستخدم', 'Order' => 'وصل', 'TeacherPayout' => 'سحب', 'ClassroomSession' => 'حصة', 'ContentReport' => 'بلاغ', 'Role' => 'دور', 'ExamPaper' => 'امتحان', 'SessionRecording' => 'تسجيل', 'StudyCohort' => 'فوج']),
                Filter::make('period')->schema([
                    DatePicker::make('from')->label('من'),
                    DatePicker::make('until')->label('إلى'),
                ])->query(fn (Builder $query, array $data) => $query
                    ->when($data['from'] ?? null, fn ($q, $d) => $q->whereDate('created_at', '>=', $d))
                    ->when($data['until'] ?? null, fn ($q, $d) => $q->whereDate('created_at', '<=', $d))),
            ])
            ->recordActions([ViewAction::make()]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الإجراء')->columns(3)->columnSpanFull()->schema([
                TextEntry::make('action')->label('الإجراء')->badge(),
                TextEntry::make('actor_name')->label('المنفّذ')->placeholder('النظام'),
                TextEntry::make('actor_role')->label('الدور')->placeholder('—'),
                TextEntry::make('permission')->label('الصلاحية')->formatStateUsing(fn ($state) => $state ? AdminAccessCatalog::label($state) : '—'),
                TextEntry::make('subject_label')->label('على')->placeholder('—'),
                TextEntry::make('created_at')->label('الوقت')->dateTime('Y-m-d H:i:s'),
                TextEntry::make('reason')->label('السبب')->placeholder('—')->columnSpan(3),
                TextEntry::make('ip')->label('IP')->placeholder('—'),
                TextEntry::make('user_agent')->label('الجهاز')->placeholder('—')->columnSpan(2),
            ]),
            Section::make('القيم')->columns(2)->columnSpanFull()->schema([
                KeyValueEntry::make('before')->label('قبل')->placeholder('—')->getStateUsing(fn (AdminAuditLog $r) => self::flat($r->before)),
                KeyValueEntry::make('after')->label('بعد')->placeholder('—')->getStateUsing(fn (AdminAuditLog $r) => self::flat($r->after)),
            ]),
        ]);
    }

    /** @return array<string, string> */
    private static function flat(?array $values): array
    {
        return collect($values ?? [])->map(fn ($v) => match (true) {
            $v === null => '—',
            is_bool($v) => $v ? 'نعم' : 'لا',
            is_scalar($v) => (string) $v,
            default => json_encode($v, JSON_UNESCAPED_UNICODE),
        })->all();
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListAuditLogs::route('/'),
            'view' => Pages\ViewAuditLog::route('/{record}'),
        ];
    }
}
