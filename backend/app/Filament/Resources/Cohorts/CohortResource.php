<?php

namespace App\Filament\Resources\Cohorts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\ContentActions;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Services\Admin\StaffScopeService;
use BackedEnum;
use Filament\Actions\ViewAction;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

class CohortResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'cohorts.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = StudyCohort::class;

    protected static ?string $slug = 'cohorts';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedUserGroup;

    protected static string | UnitEnum | null $navigationGroup = 'التعليم والمحتوى';

    protected static ?string $navigationLabel = 'الأفواج';

    protected static ?string $modelLabel = 'فوج';

    protected static ?string $pluralModelLabel = 'الأفواج';

    protected static ?int $navigationSort = 1;

    protected static bool $isGloballySearchable = false;

    public static function getEloquentQuery(): Builder
    {
        return app(StaffScopeService::class)->cohorts(
            parent::getEloquentQuery()->with('teacher:id,name,wilaya')->withCount(['sessions', 'recordings']),
            static::staff()
        );
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الفوج')->searchable()->weight('bold')->description(fn (StudyCohort $r) => $r->cohort_code),
                TextColumn::make('teacher.name')->label('الأستاذ')->searchable(),
                TextColumn::make('subject')->label('المادة')->badge()->color('gray'),
                TextColumn::make('academic_level')->label('المستوى')->limit(22),
                TextColumn::make('enrolled_count')->label('المسجلون')
                    ->formatStateUsing(fn ($state, StudyCohort $r) => $state . ' / ' . ($r->max_students ?: '∞'))->sortable(),
                TextColumn::make('offers')->label('العروض')->listWithLineBreaks()
                    ->getStateUsing(fn (StudyCohort $r) => self::offerLines($r)),
                TextColumn::make('sessions_count')->label('الحصص')->sortable(),
                IconColumn::make('is_active')->label('نشط')->boolean(),
            ])
            ->filters([TernaryFilter::make('is_active')->label('نشط')])
            ->recordActions([ViewAction::make(), ContentActions::togglePublished('cohorts.manage', 'is_active', 'cohort')]);
    }

    /** @return list<string> every offer this cohort sells, with its own price */
    private static function offerLines(StudyCohort $cohort): array
    {
        return collect(StudyCohort::PACKAGES)
            ->filter(fn (string $package) => $cohort->sellsPackage($package))
            ->map(fn (string $package) => Order::PRODUCT_LABELS[$package] . ': ' . ($cohort->priceOf($package) > 0 ? AdminFormat::dzd($cohort->priceOf($package)) : 'مجاني'))
            ->when($cohort->extra_sessions_is_paid && $cohort->extra_session_price_dzd > 0,
                fn ($lines) => $lines->push('حصة إضافية: ' . AdminFormat::dzd($cohort->extra_session_price_dzd)))
            ->values()->all();
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الفوج')->columns(4)->columnSpanFull()->schema([
                TextEntry::make('name')->label('الاسم')->weight('bold'),
                TextEntry::make('cohort_code')->label('الرمز')->copyable(),
                TextEntry::make('teacher.name')->label('الأستاذ'),
                TextEntry::make('subject')->label('المادة'),
                TextEntry::make('academic_level')->label('المستوى'),
                TextEntry::make('stream')->label('الشعبة')->placeholder('—'),
                TextEntry::make('enrolled_count')->label('المسجلون'),
                TextEntry::make('max_students')->label('السعة')->placeholder('غير محدودة'),
                TextEntry::make('offers')->label('العروض')->listWithLineBreaks()
                    ->getStateUsing(fn (StudyCohort $r) => self::offerLines($r)),
                TextEntry::make('is_active')->label('الحالة')->formatStateUsing(fn ($state) => $state ? 'نشط' : 'مغلق')->badge(),
            ]),
            Section::make('التلاميذ')->columnSpanFull()->collapsible()->schema([
                RepeatableEntry::make('members')->hiddenLabel()
                    ->schema([
                        TextEntry::make('student.name')->label('التلميذ'),
                        TextEntry::make('status')->label('الحالة')->badge(),
                        TextEntry::make('sessions_quota')->label('الرصيد'),
                        TextEntry::make('sessions_attended')->label('حضر'),
                        TextEntry::make('ends_at')->label('ينتهي')->date('Y-m-d')->placeholder('—'),
                    ])
                    ->columns(5)
                    ->placeholder('لا يوجد تلاميذ'),
            ]),
        ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListCohorts::route('/'),
            'view' => Pages\ViewCohort::route('/{record}'),
        ];
    }
}
