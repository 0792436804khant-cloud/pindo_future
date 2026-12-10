<?php

namespace App\Filament\Resources\Payouts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\TeacherPayout;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\PlatformSettings;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Textarea;
use Filament\Infolists\Components\TextEntry;
use Filament\Notifications\Notification;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Teacher payout requests: maker-checker above the threshold, masked bank details. */
class PayoutResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'payouts.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = TeacherPayout::class;

    protected static ?string $slug = 'payouts';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedBanknotes;

    protected static string | UnitEnum | null $navigationGroup = 'المالية';

    protected static ?string $navigationLabel = 'سحوبات الأساتذة';

    protected static ?string $modelLabel = 'طلب سحب';

    protected static ?string $pluralModelLabel = 'سحوبات الأساتذة';

    protected static ?int $navigationSort = 2;

    protected static bool $isGloballySearchable = false;

    public const STATUSES = ['requested' => 'جديد', 'processing' => 'موافقة أولى', 'completed' => 'محوَّل', 'rejected' => 'مرفوض'];

    public static function getNavigationBadge(): ?string
    {
        $n = TeacherPayout::whereIn('status', ['requested', 'processing'])->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with('teacher:id,name,email,phone,wilaya');
    }

    /** Full account numbers only for the people who approve payouts. */
    public static function account(TeacherPayout $p): string
    {
        $raw = $p->ccp_account ?: ($p->bank_account_rib ?: $p->destination_account);

        return static::allows('payouts.approve') ? (string) $raw : PayoutReviewService::maskAccount($raw);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('payout_reference')->label('المرجع')->searchable()->copyable(),
                TextColumn::make('teacher.name')->label('الأستاذ')->searchable(),
                TextColumn::make('amount')->label('المبلغ')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->sortable()->weight('bold'),
                TextColumn::make('payout_method')->label('الطريقة')->badge()->color('gray'),
                TextColumn::make('account')->label('الحساب')->getStateUsing(fn (TeacherPayout $r) => self::account($r))->fontFamily('mono'),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                    ->color(fn ($state) => match ($state) { 'completed' => 'success', 'requested' => 'warning', 'processing' => 'info', 'rejected' => 'danger', default => 'gray' }),
                TextColumn::make('dual')->label('موافقتان؟')->badge()
                    ->getStateUsing(fn (TeacherPayout $r) => app(PayoutReviewService::class)->needsSecondApproval($r) ? 'نعم' : 'لا')
                    ->color(fn ($state) => $state === 'نعم' ? 'warning' : 'gray'),
                TextColumn::make('created_at')->label('الطلب')->since()->sortable(),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->options(self::STATUSES),
            ])
            ->recordActions([ViewAction::make(), self::approveAction(), self::rejectAction()]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('طلب السحب')->columns(3)->columnSpanFull()->schema([
                TextEntry::make('payout_reference')->label('المرجع')->copyable(),
                TextEntry::make('amount')->label('المبلغ')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->weight('bold'),
                TextEntry::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state),
                TextEntry::make('teacher.name')->label('الأستاذ'),
                TextEntry::make('teacher.phone')->label('هاتف الأستاذ')->placeholder('—'),
                TextEntry::make('payout_method')->label('الطريقة'),
                TextEntry::make('account_holder_name')->label('صاحب الحساب')->placeholder('—'),
                TextEntry::make('bank_name')->label('البنك')->placeholder('—'),
                TextEntry::make('account')->label('رقم الحساب')->getStateUsing(fn (TeacherPayout $r) => self::account($r))->copyable(fn () => static::allows('payouts.approve')),
                TextEntry::make('first_approval')->label('الموافقة الأولى')
                    ->getStateUsing(fn (TeacherPayout $r) => $r->first_approved_by
                        ? (\App\Models\User::find($r->first_approved_by)?->name ?? '#' . $r->first_approved_by) . ' — ' . $r->first_approved_at?->format('Y-m-d H:i')
                        : null)
                    ->placeholder('—'),
                TextEntry::make('admin_notes')->label('ملاحظات الإدارة')->placeholder('—'),
                TextEntry::make('rejection_reason')->label('سبب الرفض')->placeholder('—'),
            ]),
        ]);
    }

    public static function approveAction(): Action
    {
        return Action::make('approvePayout')
            ->label(fn (TeacherPayout $record) => $record->status === 'processing' ? 'الموافقة الثانية' : 'موافقة وتحويل')
            ->icon(Heroicon::OutlinedCheckCircle)
            ->color('success')
            ->visible(fn (TeacherPayout $record) => in_array($record->status, ['requested', 'processing'], true) && static::allows('payouts.approve'))
            ->modalDescription(fn (TeacherPayout $record) => app(PayoutReviewService::class)->needsSecondApproval($record)
                ? 'هذا المبلغ يتجاوز ' . AdminFormat::dzd(app(PlatformSettings::class)->float('payouts.dual_approval_threshold')) . ' ويحتاج موافقة شخصين مختلفين.'
                : 'أكّد أنك حوّلت المبلغ فعلاً إلى حساب الأستاذ.')
            ->schema([Textarea::make('notes')->label('ملاحظة (رقم عملية التحويل مثلاً)')->maxLength(500)])
            ->action(function (TeacherPayout $record, array $data) {
                $stage = null;
                RunsAdminActions::run(function () use ($record, $data, &$stage) {
                    $stage = app(PayoutReviewService::class)->approve($record, static::staff(), $data['notes'] ?? null)['status'];
                }, 'تم تسجيل الموافقة.');
                if ($stage === 'awaiting_second') {
                    Notification::make()->title('بانتظار الموافقة الثانية من شخص آخر')->info()->send();
                }
            });
    }

    public static function rejectAction(): Action
    {
        return Action::make('rejectPayout')
            ->label('رفض')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (TeacherPayout $record) => in_array($record->status, ['requested', 'processing'], true) && static::allows('payouts.approve'))
            ->schema([UserActions::reasonField('السبب الذي سيصل للأستاذ')])
            ->action(fn (TeacherPayout $record, array $data) => RunsAdminActions::run(
                fn () => app(PayoutReviewService::class)->reject($record, $data['reason'], static::staff()),
                'تم رفض الطلب وإرجاع الرصيد.'
            ));
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListPayouts::route('/'),
            'view' => Pages\ViewPayout::route('/{record}'),
        ];
    }
}
