<?php

namespace App\Filament\Resources\SupportCases;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Filament\Resources\Receipts\ReceiptResource;
use App\Models\Order;
use App\Models\SupportCase;
use App\Models\TeacherEarning;
use App\Services\Payments\ReviewDelay;
use App\Services\Support\SupportCaseService;
use App\Support\PostalAccount;
use BackedEnum;
use Closure;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\FileUpload;
use Filament\Forms\Components\Radio;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Infolists\Components\ImageEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Infolists\Components\ViewEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Enums\Width;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Complaints about receipts and questions to the support team. */
class SupportCaseResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'receipts.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = SupportCase::class;

    protected static ?string $slug = 'cases';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedLifebuoy;

    protected static string | UnitEnum | null $navigationGroup = 'المالية';

    protected static ?string $navigationLabel = 'الشكاوى والدعم';

    protected static ?string $modelLabel = 'ملف';

    protected static ?string $pluralModelLabel = 'الشكاوى والدعم';

    protected static ?int $navigationSort = 3;

    protected static bool $isGloballySearchable = false;

    public static function getNavigationBadge(): ?string
    {
        $n = SupportCase::waitingForStaff()->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'danger';
    }

    public static function getNavigationBadgeTooltip(): ?string
    {
        return 'تنتظر ردك';
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['user:id,name,role,email,phone,student_id', 'resolver:id,name', 'order.user:id,name', 'order.cohort.teacher:id,name,teacher_id', 'order.course.teacher:id,name,teacher_id', 'order.classroomSession']);
    }

    private static function statusLabel(SupportCase $case): string
    {
        return match (true) {
            ! $case->isOpen() => SupportCase::DECISIONS[$case->decision] ?? 'مغلق',
            $case->waiting_on === SupportCase::WAITING_STAFF => 'ينتظر ردك',
            default => 'ينتظر رده',
        };
    }

    private static function statusColor(SupportCase $case): string
    {
        return ! $case->isOpen() ? 'gray' : ($case->waiting_on === SupportCase::WAITING_STAFF ? 'danger' : 'info');
    }

    public static function table(Table $table): Table
    {
        return $table
            // Whoever has waited longest for us first.
            ->defaultSort(fn (Builder $query) => $query->orderByRaw("case when status = 'open' and waiting_on = 'staff' then 0 when status = 'open' then 1 else 2 end")->orderBy('waiting_since'))
            ->poll('30s')
            ->recordUrl(fn (SupportCase $record) => static::getUrl('view', ['record' => $record]))
            ->columns([
                TextColumn::make('user.name')->label('صاحبها')->searchable()->weight('bold')
                    ->description(fn (SupportCase $r) => AdminFormat::ROLES[$r->user?->role] ?? null),
                TextColumn::make('category')->label('المشكلة')->badge()->color(fn (SupportCase $r) => $r->order_id ? 'warning' : 'gray')
                    ->formatStateUsing(fn (SupportCase $r) => $r->reasonLabel()),
                TextColumn::make('order.order_number')->label('الوصل')->placeholder('بلا وصل')->searchable()
                    ->description(fn (SupportCase $r) => $r->order ? AdminFormat::dzd($r->order->amount) . '، ' . (ReceiptResource::STATUSES[$r->order->status] ?? $r->order->status) : null),
                TextColumn::make('place')->label('الأستاذ والفوج')->placeholder('—')->wrap()
                    ->getStateUsing(fn (SupportCase $r) => $r->order ? ReceiptResource::teacherLabel($r->order->taughtBy()) : null)
                    ->description(fn (SupportCase $r) => $r->order ? ReceiptResource::placeLabel($r->order) : null),
                TextColumn::make('status')->label('الحالة')->badge()->formatStateUsing(fn (SupportCase $r) => self::statusLabel($r))
                    ->color(fn (SupportCase $r) => self::statusColor($r)),
                TextColumn::make('waiting_since')->label('منذ')->since(),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->default(SupportCase::STATUS_OPEN)
                    ->options([SupportCase::STATUS_OPEN => 'مفتوحة', SupportCase::STATUS_CLOSED => 'مغلقة']),
                SelectFilter::make('kind')->label('النوع')->options(['receipt' => 'شكوى على وصل', 'question' => 'طلب دعم', 'admin' => 'رسالة من الإدارة'])
                    ->query(fn (Builder $query, array $data) => match ($data['value'] ?? null) {
                        'receipt' => $query->whereNotNull('order_id'),
                        'question' => $query->whereNull('order_id')->where('category', '!=', SupportCase::FROM_ADMIN),
                        'admin' => $query->where('category', SupportCase::FROM_ADMIN),
                        default => $query,
                    }),
            ])
            ->recordActions([ViewAction::make()->label('فتح')]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(2)->columnSpanFull()->schema([
                Section::make('المحادثة')->columnSpan(1)->schema([
                    ViewEntry::make('conversation')->hiddenLabel()->view('filament.components.case-conversation')
                        ->state(fn (SupportCase $r) => $r->messages()->with('sender:id,name')->get()),
                ]),
                Grid::make(1)->columnSpan(1)->schema([
                    Section::make('الملف')->columns(2)->schema([
                        TextEntry::make('status')->label('الحالة')->badge()->formatStateUsing(fn (SupportCase $r) => self::statusLabel($r))
                            ->color(fn (SupportCase $r) => self::statusColor($r)),
                        TextEntry::make('created_at')->label('فُتح')->dateTime('Y-m-d H:i', 'Africa/Algiers'),
                        TextEntry::make('user.name')->label('صاحبه')->weight('bold')
                            ->helperText(fn (SupportCase $r) => collect([AdminFormat::ROLES[$r->user?->role] ?? null, $r->user?->student_id])->filter()->implode(' · ')),
                        TextEntry::make('user.phone')->label('الهاتف')->placeholder('—')->copyable(),
                        TextEntry::make('decision_note')->label('ملاحظة القرار')->columnSpanFull()->visible(fn (SupportCase $r) => filled($r->decision_note)),
                        TextEntry::make('refund_amount')->label('المبلغ المُرجع')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))
                            ->helperText(fn (SupportCase $r) => "العملية: {$r->refund_reference}")->visible(fn (SupportCase $r) => $r->refund_amount !== null),
                        TextEntry::make('added')->label('التعويض')->visible(fn (SupportCase $r) => $r->added_days + $r->added_sessions > 0)
                            ->getStateUsing(fn (SupportCase $r) => "أيام: {$r->added_days}، حصص: {$r->added_sessions}"),
                        TextEntry::make('resolver.name')->label('أغلقه')->visible(fn (SupportCase $r) => $r->resolver !== null),
                    ]),
                    Section::make('الوصل')->columns(2)->visible(fn (SupportCase $r) => $r->order !== null)
                        ->headerActions([
                            Action::make('openReceipt')->label('فتح صفحة الوصل')->link()->icon(Heroicon::OutlinedArrowTopRightOnSquare)
                                ->url(fn (SupportCase $record) => $record->order_id ? ReceiptResource::getUrl('view', ['record' => $record->order_id]) : null),
                        ])
                        ->schema([
                            TextEntry::make('order.status')->label('حالته')->badge()->formatStateUsing(fn ($state) => ReceiptResource::STATUSES[$state] ?? $state)
                                ->helperText(fn (SupportCase $r) => $r->order?->rejection_reason),
                            TextEntry::make('chosen')->label('الباقة')->getStateUsing(fn (SupportCase $r) => $r->order?->productLabel()),
                            TextEntry::make('teacher')->label('الأستاذ')->placeholder('—')->getStateUsing(fn (SupportCase $r) => ReceiptResource::teacherLabel($r->order?->taughtBy())),
                            TextEntry::make('place')->label('الفوج')->getStateUsing(fn (SupportCase $r) => $r->order ? ReceiptResource::placeLabel($r->order) : null),
                            TextEntry::make('price')->label('السعر')->weight('bold')->getStateUsing(fn (SupportCase $r) => AdminFormat::dzd($r->order?->amount)),
                            TextEntry::make('received')->label('المدفوع')->weight('bold')->placeholder('لم يُكتب')
                                ->getStateUsing(fn (SupportCase $r) => $r->order?->receivedAmount() === null ? null : AdminFormat::dzd($r->order->receivedAmount())),
                            TextEntry::make('order.sender_account')->label('حساب المرسل')->placeholder('لم يُكتب')->copyable()
                                ->formatStateUsing(fn (string $state) => "\u{2066}" . PostalAccount::format($state) . "\u{2069}"),
                            TextEntry::make('order.tx_reference')->label('رقم العملية')->placeholder('لم يُكتب')->copyable(),
                            TextEntry::make('lost')->label('وقت ضاع في الرد')
                                ->getStateUsing(fn (SupportCase $r) => $r->order ? self::lostText($r->order) : null),
                            TextEntry::make('earning')->label('ربح الأستاذ')->placeholder('لم يُحتسب بعد')
                                ->getStateUsing(fn (SupportCase $r) => self::earningText($r)),
                            ImageEntry::make('receipt')->label('صورة الوصل')->columnSpanFull()->imageHeight(360)->placeholder('لا توجد صورة')
                                ->getStateUsing(fn (SupportCase $r) => $r->order?->receiptViewUrl())
                                ->extraImgAttributes(['style' => 'object-fit:contain;width:100%', 'loading' => 'lazy'])
                                ->url(fn (SupportCase $r) => $r->order?->receiptViewUrl(), shouldOpenInNewTab: true),
                        ]),
                ]),
            ]),
        ]);
    }

    private static function lostText(Order $order): string
    {
        $lost = app(ReviewDelay::class)->lateDays($order);

        return $lost === 0 ? 'لا شيء' : "أيام: {$lost}" . ($order->credited_days > 0 ? "، أُعيد منها: {$order->credited_days}" : '، لم تُعد له');
    }

    private static function earningText(SupportCase $case): ?string
    {
        $lines = TeacherEarning::where('order_id', $case->order_id)->get();
        if ($lines->isEmpty()) {
            return null;
        }
        $state = match (true) {
            $lines->contains('status', TeacherEarning::STATUS_HELD) => 'معلّق حتى قرارك',
            $lines->contains('status', TeacherEarning::STATUS_PENDING) => 'في طلب سحب',
            $lines->contains('status', TeacherEarning::STATUS_PAID_OUT) => 'سُحب',
            default => 'متاح له',
        };

        return AdminFormat::dzd($lines->sum('net_amount')) . "، {$state}";
    }

    /** @return list<Action|ActionGroup> */
    public static function tools(): array
    {
        $service = fn () => app(SupportCaseService::class);
        $status = fn (SupportCase $r, string ...$in) => $r->isOpen() && $r->order !== null && in_array($r->order->status, $in, true);

        return [
            self::tool('answer', 'رد', Heroicon::OutlinedChatBubbleLeftRight, 'primary', 'receipts.approve', fn (SupportCase $r) => $r->isOpen(),
                fn () => [
                    Textarea::make('message')->label('رسالتك (تصله في التطبيق)')->rows(4)->maxLength(2000)->requiredWithout('image')
                        ->validationMessages(['required_without' => 'اكتب رسالة أو أرفق صورة.']),
                    FileUpload::make('image')->label('صورة (اختياري)')->image()->acceptedFileTypes(['image/jpeg', 'image/png', 'image/webp'])->maxSize(8192)->storeFiles(false),
                ],
                fn (SupportCase $r, array $data) => $service()->answer($r, static::staff(), $data['message'] ?? null, $data['image'] ?? null), 'أُرسل ردك.'),

            ActionGroup::make([
                self::tool('approve', 'قبول الوصل', Heroicon::OutlinedCheckCircle, 'success', 'receipts.approve',
                    fn (SupportCase $r) => $status($r, Order::STATUS_PENDING, Order::STATUS_FAILED),
                    fn (SupportCase $record) => $record->order ? ReceiptResource::approvalSchema($record->order) : [],
                    fn (SupportCase $r, array $data) => $service()->approveReceipt($r, static::staff(), (float) $data['received'], $data['reason'] ?? null),
                    'قُبل الوصل وفُتح الاشتراك.')
                    ->modalWidth(Width::FiveExtraLarge)
                    ->modalDescription(fn (SupportCase $record) => $record->order && ($days = app(ReviewDelay::class)->days($record->order, $record))
                        ? "يُفتح ما اشتراه التلميذ، وتُضاف له أيام عن الوقت الضائع: {$days}." : 'يُفتح ما اشتراه التلميذ وتُحتسب المستحقات.'),
                self::tool('compensate', 'تعويض الوقت', Heroicon::OutlinedGift, 'info', 'receipts.approve',
                    fn (SupportCase $r) => $status($r, Order::STATUS_COMPLETED) && $r->order->package_type !== Order::PRODUCT_EXTRA_SESSION,
                    fn (SupportCase $record) => [
                        TextInput::make('days')->label('أيام تُضاف')->required()->numeric()->integer()->minValue(0)->maxValue(60)
                            ->default($record->order ? max(0, app(ReviewDelay::class)->lateDays($record->order) - $record->order->credited_days) : 0)
                            ->helperText($record->order ? 'وقت ضاع في الرد: ' . self::lostText($record->order) : null),
                        TextInput::make('sessions')->label('حصص تُضاف')->required()->numeric()->integer()->minValue(0)->maxValue(30)->default(0),
                        UserActions::reasonField('السبب (يقرؤه التلميذ)'),
                    ],
                    fn (SupportCase $r, array $data) => $service()->compensate($r, static::staff(), (int) $data['days'], (int) $data['sessions'], $data['reason']), 'أُضيف التعويض.'),
                self::tool('refund', 'تسجيل إرجاع المال', Heroicon::OutlinedBanknotes, 'danger', 'payouts.approve',
                    fn (SupportCase $r) => $status($r, Order::STATUS_PENDING, Order::STATUS_FAILED, Order::STATUS_COMPLETED) && $service()->refundable($r->order) >= 1,
                    fn (SupportCase $record) => [
                        TextInput::make('amount')->label('المبلغ الذي أرجعته (دج)')->required()->numeric()->minValue(1)
                            ->default($record->order ? app(SupportCaseService::class)->refundable($record->order) : null),
                        TextInput::make('reference')->label('رقم عملية التحويل')->required()->maxLength(100),
                        Toggle::make('close_access')->label('إغلاق ما فتحه هذا الدفع')->default(true)
                            ->helperText('اتركه مغلقاً إن أرجعت جزءاً فقط ويبقى الاشتراك مفتوحاً.')
                            ->visible($record->order?->status === Order::STATUS_COMPLETED),
                        UserActions::reasonField('السبب (يقرؤه التلميذ)'),
                    ],
                    fn (SupportCase $r, array $data) => $service()->refund($r, static::staff(), (float) $data['amount'], $data['reference'], (bool) ($data['close_access'] ?? true), $data['reason']),
                    'سُجّل الإرجاع.')
                    ->modalDescription('أرجع المال أولاً من حسابك البريدي، ثم سجّله هنا. المنصة لا تحوّل المال، بل تخصمه من رصيد الأستاذ وتُخبر التلميذ.'),
            ])->label('حل على الوصل')->icon(Heroicon::OutlinedReceiptPercent)->color('success')->button(),

            self::tool('finish', 'إغلاق', Heroicon::OutlinedLockClosed, 'gray', 'receipts.approve', fn (SupportCase $r) => $r->isOpen(),
                fn () => [
                    Radio::make('solved')->label('النتيجة')->required()->options(['yes' => 'حُلّت المشكلة', 'no' => 'الشكوى مرفوضة']),
                    UserActions::reasonField('الجواب الأخير (يقرؤه صاحبها)'),
                ],
                fn (SupportCase $r, array $data) => $service()->finish($r, static::staff(), $data['solved'] === 'yes', $data['reason']), 'أُغلق الملف وأُخبر صاحبه.'),

            self::tool('reopen', 'إعادة فتح', Heroicon::OutlinedArrowUturnRight, 'warning', 'receipts.approve',
                fn (SupportCase $r) => in_array($r->decision, [SupportCase::DECISION_SOLVED, SupportCase::DECISION_DISMISSED], true),
                fn () => [UserActions::reasonField()],
                fn (SupportCase $r, array $data) => $service()->reopen($r, static::staff(), $data['reason']), 'أُعيد فتح الملف.'),
        ];
    }

    private static function tool(string $name, string $label, Heroicon $icon, string $color, string $permission, Closure $visible, Closure $fields, Closure $do, string $done): Action
    {
        return Action::make($name)->label($label)->icon($icon)->color($color)
            ->visible(fn (SupportCase $record) => static::allows($permission) && $visible($record))
            ->schema($fields)
            ->action(function (SupportCase $record, array $data) use ($do, $done) {
                RunsAdminActions::run(fn () => $do($record, $data), $done);
                $record->refresh();
            });
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListSupportCases::route('/'),
            'view' => Pages\ViewSupportCase::route('/{record}'),
        ];
    }
}
