<?php

namespace App\Filament\Resources\Receipts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\Order;
use App\Services\Admin\ReceiptReviewService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ViewAction;
use Filament\Infolists\Components\ImageEntry;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** BaridiMob / CCP payment receipts: review, duplicate detection, approve or reject. */
class ReceiptResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'receipts.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = Order::class;

    protected static ?string $slug = 'receipts';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedReceiptPercent;

    protected static string | UnitEnum | null $navigationGroup = 'المالية';

    protected static ?string $navigationLabel = 'وصولات الدفع';

    protected static ?string $modelLabel = 'وصل';

    protected static ?string $pluralModelLabel = 'وصولات الدفع';

    protected static ?int $navigationSort = 1;

    protected static bool $isGloballySearchable = false;

    public const STATUSES = ['pending' => 'قيد المراجعة', 'completed' => 'مقبول', 'failed' => 'مرفوض', 'refunded' => 'مسترجع'];

    public static function getNavigationBadge(): ?string
    {
        $n = Order::where('status', Order::STATUS_PENDING)->whereNotNull('receipt_image_path')->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'warning';
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['user:id,name,email,student_id,wilaya', 'cohort:id,name,teacher_id', 'cohort.teacher:id,name']);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->poll('20s')
            ->columns([
                TextColumn::make('order_number')->label('الطلب')->searchable()->copyable()
                    ->description(fn (Order $r) => $r->tx_reference ? "مرجع: {$r->tx_reference}" : null),
                TextColumn::make('user.name')->label('التلميذ')->searchable(),
                TextColumn::make('cohort.name')->label('الفوج')->placeholder('—')->limit(30),
                TextColumn::make('amount')->label('المبلغ')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->sortable(),
                IconColumn::make('duplicate')->label('تكرار؟')->boolean()
                    ->getStateUsing(fn (Order $r) => self::hasDuplicate($r))
                    ->trueIcon(Heroicon::OutlinedExclamationTriangle)->trueColor('danger')->falseIcon(Heroicon::OutlinedCheckCircle)->falseColor('gray')
                    ->tooltip(fn (Order $r) => self::hasDuplicate($r) ? 'نفس صورة الوصل أو رقم العملية مستعمل في طلب آخر' : null),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                    ->color(fn ($state) => match ($state) { 'completed' => 'success', 'pending' => 'warning', 'failed' => 'danger', default => 'gray' }),
                TextColumn::make('created_at')->label('أُرسل')->since()->sortable(),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->options(self::STATUSES)->default('pending'),
            ])
            ->recordActions([
                ViewAction::make()->label('مراجعة'),
                self::approveAction(),
                self::rejectAction(),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(2)->columnSpanFull()->schema([
                Section::make('صورة الوصل')->columnSpan(1)->schema([
                    ImageEntry::make('receipt')->hiddenLabel()
                        ->getStateUsing(fn (Order $r) => $r->receiptViewUrl())
                        ->imageHeight(520)
                        ->extraImgAttributes(['style' => 'object-fit:contain;width:100%', 'loading' => 'lazy'])
                        ->url(fn (Order $r) => $r->receiptViewUrl(), shouldOpenInNewTab: true)
                        ->placeholder('لا توجد صورة'),
                ]),
                Section::make('تفاصيل الطلب')->columnSpan(1)->schema([
                    TextEntry::make('order_number')->label('رقم الطلب')->copyable(),
                    TextEntry::make('tx_reference')->label('رقم العملية BaridiMob')->placeholder('—')->copyable(),
                    TextEntry::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state),
                    TextEntry::make('amount')->label('المبلغ المصرّح')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->weight('bold'),
                    TextEntry::make('expected')->label('سعر الباقة المتوقع')
                        ->getStateUsing(fn (Order $r) => $r->cohort
                            ? AdminFormat::dzd($r->cohort->resolvePackagePricing($r->package_type ?? 'full_bundle')['gross_amount'])
                            : '—'),
                    TextEntry::make('user.name')->label('التلميذ'),
                    TextEntry::make('user.student_id')->label('رقم التلميذ')->placeholder('—'),
                    TextEntry::make('cohort.name')->label('الفوج')->placeholder('—'),
                    TextEntry::make('cohort.teacher.name')->label('الأستاذ')->placeholder('—'),
                    TextEntry::make('payment_method')->label('طريقة الدفع'),
                    TextEntry::make('created_at')->label('تاريخ الإرسال')->dateTime('Y-m-d H:i'),
                    TextEntry::make('rejection_reason')->label('سبب الرفض')->placeholder('—'),
                ]),
            ]),
            Section::make('تحذير: احتمال وصل مكرر')->columnSpanFull()
                ->icon(Heroicon::OutlinedExclamationTriangle)->iconColor('danger')
                ->visible(fn (Order $r) => self::hasDuplicate($r))
                ->schema([
                    RepeatableEntry::make('duplicates')->hiddenLabel()
                        ->getStateUsing(fn (Order $r) => app(ReceiptReviewService::class)->duplicatesOf($r)
                            ->map(fn (Order $o) => [
                                'order' => $o->order_number,
                                'student' => $o->user?->name,
                                'status' => self::STATUSES[$o->status] ?? $o->status,
                                'match' => $o->receipt_hash === $r->receipt_hash ? 'نفس الصورة' : 'نفس رقم العملية',
                                'date' => $o->created_at?->format('Y-m-d H:i'),
                            ])->all())
                        ->columns(5)
                        ->schema([
                            TextEntry::make('order')->label('الطلب'),
                            TextEntry::make('student')->label('التلميذ'),
                            TextEntry::make('match')->label('التطابق')->badge()->color('danger'),
                            TextEntry::make('status')->label('الحالة'),
                            TextEntry::make('date')->label('التاريخ'),
                        ]),
                ]),
        ]);
    }

    public static function hasDuplicate(Order $order): bool
    {
        static $cache = [];

        return $cache[$order->id] ??= app(ReceiptReviewService::class)->duplicatesOf($order)->isNotEmpty();
    }

    public static function approveAction(): Action
    {
        return Action::make('approveReceipt')
            ->label('قبول')
            ->icon(Heroicon::OutlinedCheckCircle)
            ->color('success')
            ->visible(fn (Order $record) => $record->status === Order::STATUS_PENDING && static::allows('receipts.approve'))
            ->requiresConfirmation()
            ->modalHeading('قبول الوصل وتفعيل الاشتراك')
            ->modalDescription(fn (Order $record) => self::hasDuplicate($record)
                ? '⚠️ هذا الوصل يشبه وصلاً آخر (نفس الصورة أو رقم العملية). تأكد قبل القبول.'
                : 'سيُفعَّل اشتراك التلميذ وتُحتسب مستحقات الأستاذ.')
            ->action(fn (Order $record) => RunsAdminActions::run(
                fn () => app(ReceiptReviewService::class)->approve($record, static::staff()),
                'تم قبول الوصل وتفعيل الاشتراك.'
            ));
    }

    public static function rejectAction(): Action
    {
        return Action::make('rejectReceipt')
            ->label('رفض')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (Order $record) => $record->status === Order::STATUS_PENDING && static::allows('receipts.approve'))
            ->schema([
                \Filament\Forms\Components\Select::make('preset')->label('سبب جاهز')->options([
                    'الوصل غير واضح.' => 'غير واضح',
                    'المبلغ في الوصل لا يطابق سعر الباقة.' => 'المبلغ غير مطابق',
                    'هذا الوصل مستعمل في طلب سابق.' => 'وصل مكرر',
                    'لم نجد هذه العملية في حساب المنصة.' => 'العملية غير موجودة',
                ])->live()->afterStateUpdated(fn ($state, $set) => $set('reason', $state)),
                UserActions::reasonField('السبب الذي سيصل للتلميذ'),
            ])
            ->action(fn (Order $record, array $data) => RunsAdminActions::run(
                fn () => app(ReceiptReviewService::class)->reject($record, $data['reason'], static::staff()),
                'تم رفض الوصل وإشعار التلميذ.'
            ));
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListReceipts::route('/'),
            'view' => Pages\ViewReceipt::route('/{record}'),
        ];
    }
}
