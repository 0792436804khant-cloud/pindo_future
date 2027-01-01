<?php

namespace App\Filament\Resources\Cohorts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\ContentActions;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\CohortFreeAgreement;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Services\Admin\StaffScopeService;
use App\Services\Cohorts\FreeCohortService;
use BackedEnum;
use Filament\Actions\ActionGroup;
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

    /** Free cohorts waiting for the administration, among those this staff member sees. */
    public static function freeWaiting(): int
    {
        return static::getEloquentQuery()->where('free_status', CohortFreeAgreement::PENDING)->count();
    }

    public static function getNavigationBadge(): ?string
    {
        return ($count = static::freeWaiting()) > 0 ? (string) $count : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'warning';
    }

    public static function getNavigationBadgeTooltip(): ?string
    {
        return 'أفواج مجانية تنتظر موافقتك';
    }

    public static function getEloquentQuery(): Builder
    {
        return app(StaffScopeService::class)->cohorts(
            parent::getEloquentQuery()->with(['teacher:id,name,wilaya', 'institution:id,name,owner_id', 'freeAgreement'])->withCount(['sessions', 'recordings']),
            static::staff()
        );
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الفوج')->searchable()->weight('bold')->description(fn (StudyCohort $r) => $r->cohort_code),
                TextColumn::make('teacher.name')->label('الأستاذ')->searchable()->description(fn (StudyCohort $r) => $r->institution?->name),
                TextColumn::make('subject')->label('المادة')->badge()->color('gray'),
                TextColumn::make('academic_level')->label('المستوى')->limit(22),
                TextColumn::make('enrolled_count')->label('المسجلون')
                    ->formatStateUsing(fn ($state, StudyCohort $r) => $state . ' / ' . ($r->max_students ?: '∞'))->sortable(),
                TextColumn::make('offers')->label('العروض')->listWithLineBreaks()
                    ->getStateUsing(fn (StudyCohort $r) => self::offerLines($r)),
                TextColumn::make('sessions_count')->label('الحصص')->sortable(),
                TextColumn::make('free_status')->label('المجانية')->badge()->placeholder('—')
                    ->formatStateUsing(fn (StudyCohort $r) => self::freeLabel($r))
                    ->color(fn (StudyCohort $r) => self::freeColor($r)),
                IconColumn::make('is_active')->label('نشط')->boolean(),
            ])
            ->filters([TernaryFilter::make('is_active')->label('نشط')])
            ->recordActions([ViewAction::make(), ActionGroup::make([...FreeCohortActions::all(), ContentActions::togglePublished('cohorts.manage', 'is_active', 'cohort')])]);
    }

    private static function freeLabel(StudyCohort $cohort): ?string
    {
        return app(FreeCohortService::class)->state($cohort)['label'] ?? null;
    }

    private static function freeColor(StudyCohort $cohort): string
    {
        return match (true) {
            $cohort->freeEntryOpen() => 'success',
            $cohort->free_status === CohortFreeAgreement::REJECTED => 'danger',
            $cohort->free_status === CohortFreeAgreement::APPROVED => 'gray',
            default => 'warning',
        };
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
            Section::make('الفوج المجاني والاتفاق مع صاحبه')->columnSpanFull()
                ->description('لا يراه التلاميذ إلا بعد موافقتك. يرسلون طلب دخول، ويجيبهم الأستاذ أو المؤسسة، دون أي دفع.')
                ->visible(fn (StudyCohort $record) => $record->free_status !== null || $record->freeAgreements()->exists())
                ->schema([
                    TextEntry::make('free_status')->label('الحالة')->badge()->placeholder('لم يعد مجانياً')
                        ->formatStateUsing(fn (StudyCohort $record) => self::freeLabel($record))
                        ->color(fn (StudyCohort $record) => self::freeColor($record)),
                    RepeatableEntry::make('agreements')->label('سجل الاتفاقات')->columns(4)
                        ->getStateUsing(fn (StudyCohort $record) => $record->freeAgreements()->with(['requester:id,name', 'reviewer:id,name', 'accepter:id,name'])->latest('id')->limit(20)->get())
                        ->schema([
                            TextEntry::make('status')->label('الحالة')->badge()->color('gray')->formatStateUsing(fn (string $state) => CohortFreeAgreement::LABELS[$state] ?? $state),
                            TextEntry::make('requester.name')->label('طلبه')->placeholder('—'),
                            TextEntry::make('created_at')->label('تاريخ الطلب')->dateTime('Y-m-d H:i', 'Africa/Algiers'),
                            TextEntry::make('packages')->label('المجاني')->listWithLineBreaks()
                                ->getStateUsing(fn (CohortFreeAgreement $record) => array_map(fn (string $p) => Order::PRODUCT_LABELS[$p] ?? $p, $record->packages)),
                            TextEntry::make('owner_note')->label('توضيح صاحب الفوج')->placeholder('—')->columnSpan(2),
                            TextEntry::make('conditions')->label('الشروط')->placeholder('بدون شروط')->columnSpan(2)
                                ->getStateUsing(fn (CohortFreeAgreement $record) => $record->conditions()),
                            TextEntry::make('reviewer.name')->label('قرار')->placeholder('—'),
                            TextEntry::make('reviewed_at')->label('تاريخ القرار')->dateTime('Y-m-d H:i', 'Africa/Algiers')->placeholder('—'),
                            TextEntry::make('accepter.name')->label('قبل الشروط')->placeholder('—'),
                            TextEntry::make('review_note')->label('سبب الرفض')->placeholder('—'),
                        ]),
                ]),
            Section::make('التلاميذ')->columnSpanFull()->collapsible()->schema([
                RepeatableEntry::make('members')->hiddenLabel()
                    ->schema([
                        TextEntry::make('student.name')->label('التلميذ'),
                        TextEntry::make('status')->label('الحالة')->badge(),
                        TextEntry::make('sessions_quota')->label('الرصيد')->formatStateUsing(fn (CohortMember $record) => $record->hasUnlimitedSessions() ? 'دون حد' : $record->sessions_quota),
                        TextEntry::make('sessions_attended')->label('حصص محسوبة')->formatStateUsing(fn (CohortMember $record) => $record->usedLabel()),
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
