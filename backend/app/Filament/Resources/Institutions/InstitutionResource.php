<?php

namespace App\Filament\Resources\Institutions;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\Institution;
use App\Services\Admin\InstitutionReviewService;
use App\Services\Institutions\InstitutionService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use UnitEnum;

/** Language schools and academies: review from the owner's ID card, suspension. */
class InstitutionResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'institutions.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = Institution::class;

    protected static ?string $slug = 'institutions';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedBuildingLibrary;

    protected static string | UnitEnum | null $navigationGroup = 'المستخدمون';

    protected static ?string $navigationLabel = 'المدارس والأكاديميات';

    protected static ?string $modelLabel = 'مؤسسة';

    protected static ?string $pluralModelLabel = 'المدارس والأكاديميات';

    protected static ?int $navigationSort = 3;

    protected static ?string $recordTitleAttribute = 'name';

    protected static bool $isGloballySearchable = false;

    public static function getNavigationBadge(): ?string
    {
        $count = Institution::where('status', Institution::STATUS_PENDING)->whereNotNull('id_document_path')->count();

        return $count > 0 ? (string) $count : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'warning';
    }

    public static function statusColor(?string $state): string
    {
        return match ($state) {
            Institution::STATUS_APPROVED => 'success',
            Institution::STATUS_PENDING => 'warning',
            Institution::STATUS_REJECTED, Institution::STATUS_SUSPENDED => 'danger',
            default => 'gray',
        };
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->modifyQueryUsing(fn ($query) => $query->with('owner:id,name,email,phone'))
            ->columns([
                TextColumn::make('name')->label('المؤسسة')->searchable()->sortable()->weight('bold')
                    ->description(fn (Institution $r) => $r->owner?->name . ' • ' . $r->owner?->email),
                TextColumn::make('type')->label('النوع')->badge()->color('gray')
                    ->formatStateUsing(fn ($state) => InstitutionService::TYPE_LABELS[$state] ?? $state),
                TextColumn::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state))->sortable(),
                TextColumn::make('id_document_path')->label('بطاقة الهوية')->badge()
                    ->getStateUsing(fn (Institution $r) => $r->id_document_path ? 'مرفوعة' : 'لم تُرفع')
                    ->color(fn (Institution $r) => $r->id_document_path ? 'info' : 'gray'),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->formatStateUsing(fn ($state) => InstitutionService::STATUS_LABELS[$state] ?? $state)
                    ->color(fn ($state) => self::statusColor($state)),
                TextColumn::make('created_at')->label('التسجيل')->since()->sortable(),
            ])
            ->filters([
                SelectFilter::make('type')->label('النوع')->options(InstitutionService::TYPE_LABELS),
                SelectFilter::make('wilaya')->label('الولاية')->options(AdminFormat::wilayaOptions())->searchable(),
            ])
            ->recordActions([
                ViewAction::make()->label('الملف'),
                ActionGroup::make(self::decisionActions()),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        $stats = function (Institution $r, string $key) {
            static $cache = [];

            return ($cache[$r->id] ??= app(InstitutionService::class)->stats($r))[$key] ?? 0;
        };

        return $schema->components([
            Grid::make(3)->columnSpanFull()->schema([
                Section::make('المؤسسة')->columnSpan(1)->schema([
                    TextEntry::make('name')->label('الاسم')->weight('bold'),
                    TextEntry::make('type')->label('النوع')->formatStateUsing(fn ($state) => InstitutionService::TYPE_LABELS[$state] ?? $state),
                    TextEntry::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state)),
                    TextEntry::make('city')->label('المدينة')->placeholder('—'),
                    TextEntry::make('phone')->label('الهاتف')->placeholder('—'),
                    TextEntry::make('description')->label('الوصف')->placeholder('—'),
                ]),
                Section::make('المالك والمراجعة')->columnSpan(1)->schema([
                    TextEntry::make('owner.name')->label('المالك')->weight('bold'),
                    TextEntry::make('owner.email')->label('البريد')->copyable(),
                    TextEntry::make('owner.phone')->label('هاتف المالك')->placeholder('—'),
                    TextEntry::make('status')->label('الحالة')->badge()
                        ->formatStateUsing(fn ($state) => InstitutionService::STATUS_LABELS[$state] ?? $state)
                        ->color(fn ($state) => self::statusColor($state)),
                    TextEntry::make('id_document')->label('بطاقة هوية المالك')
                        ->getStateUsing(fn (Institution $r) => $r->id_document_path ? 'فتح البطاقة (رابط صالح 30 دقيقة)' : null)
                        ->url(fn (Institution $r) => app(InstitutionService::class)->idDocumentUrl($r), shouldOpenInNewTab: true)
                        ->placeholder('لم تُرفع بعد')
                        ->color('primary'),
                    TextEntry::make('review_note')->label('سبب الرفض / التعليق')->placeholder('—'),
                    TextEntry::make('reviewer.name')->label('راجعها')->placeholder('—'),
                    TextEntry::make('reviewed_at')->label('تاريخ المراجعة')->dateTime('Y-m-d H:i')->placeholder('—'),
                ]),
                Section::make('النشاط')->columnSpan(1)->schema([
                    TextEntry::make('s_teachers')->label('الأساتذة')->getStateUsing(fn (Institution $r) => $stats($r, 'teachers')),
                    TextEntry::make('s_invitations')->label('دعوات معلّقة')->getStateUsing(fn (Institution $r) => $stats($r, 'pending_invitations')),
                    TextEntry::make('s_cohorts')->label('الأفواج النشطة')->getStateUsing(fn (Institution $r) => $stats($r, 'active_cohorts')),
                    TextEntry::make('s_students')->label('التلاميذ')->getStateUsing(fn (Institution $r) => $stats($r, 'students')),
                    TextEntry::make('s_earned')->label('صافي الأرباح')->getStateUsing(fn (Institution $r) => AdminFormat::dzd($stats($r, 'net_earned'))),
                ]),
            ]),
        ]);
    }

    /** @return list<Action> */
    public static function decisionActions(): array
    {
        $review = fn () => app(InstitutionReviewService::class);

        return [
            Action::make('approveInstitution')
                ->label('قبول المؤسسة')
                ->icon(Heroicon::OutlinedCheckCircle)
                ->color('success')
                ->visible(fn (Institution $record) => in_array($record->status, [Institution::STATUS_PENDING, Institution::STATUS_REJECTED], true)
                    && $record->id_document_path && static::allows('institutions.approve'))
                ->requiresConfirmation()
                ->modalDescription('تأكد أن بطاقة الهوية واضحة وأن الاسم يطابق المالك. بعد القبول تدعو المؤسسة أساتذتها وتفتح أفواجها.')
                ->action(fn (Institution $record) => RunsAdminActions::run(
                    fn () => $review()->approve($record, static::staff()),
                    'تم قبول المؤسسة.'
                )),
            Action::make('rejectInstitution')
                ->label('رفض الملف')
                ->icon(Heroicon::OutlinedXCircle)
                ->color('danger')
                ->visible(fn (Institution $record) => $record->status === Institution::STATUS_PENDING && static::allows('institutions.approve'))
                ->schema([UserActions::reasonField('السبب الذي سيصل للمؤسسة')])
                ->action(fn (Institution $record, array $data) => RunsAdminActions::run(
                    fn () => $review()->reject($record, $data['reason'], static::staff()),
                    'تم رفض الملف وإشعار المؤسسة.'
                )),
            Action::make('suspendInstitution')
                ->label('تعليق المؤسسة')
                ->icon(Heroicon::OutlinedPauseCircle)
                ->color('warning')
                ->visible(fn (Institution $record) => $record->status === Institution::STATUS_APPROVED && static::allows('institutions.suspend'))
                ->schema([UserActions::reasonField('سبب التعليق (يصل للمؤسسة)')])
                ->action(fn (Institution $record, array $data) => RunsAdminActions::run(
                    fn () => $review()->suspend($record, $data['reason'], static::staff()),
                    'تم تعليق المؤسسة.'
                )),
            UserActions::sendMessage(fn (Institution $record) => $record->owner),
            Action::make('reinstateInstitution')
                ->label('رفع التعليق')
                ->icon(Heroicon::OutlinedPlayCircle)
                ->color('success')
                ->visible(fn (Institution $record) => $record->status === Institution::STATUS_SUSPENDED && static::allows('institutions.suspend'))
                ->requiresConfirmation()
                ->action(fn (Institution $record) => RunsAdminActions::run(
                    fn () => $review()->reinstate($record, static::staff()),
                    'رُفع التعليق.'
                )),
        ];
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListInstitutions::route('/'),
            'view' => Pages\ViewInstitution::route('/{record}'),
        ];
    }
}
