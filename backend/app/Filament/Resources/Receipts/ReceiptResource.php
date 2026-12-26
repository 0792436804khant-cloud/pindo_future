<?php

namespace App\Filament\Resources\Receipts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\Institution;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\User;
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
use Filament\Tables\Grouping\Group;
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

    private const PRODUCT_COLORS = [
        StudyCohort::PACKAGE_LIVE_ONLY => 'info',
        StudyCohort::PACKAGE_LIBRARY_ONLY => 'success',
        StudyCohort::PACKAGE_FULL_BUNDLE => 'primary',
        Order::PRODUCT_EXTRA_SESSION => 'warning',
        Order::PRODUCT_COURSE => 'gray',
    ];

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
        return parent::getEloquentQuery()->with(['user:id,name,email,student_id,wilaya', 'cohort:id,name,teacher_id,institution_id,sells_live,live_sessions_price,sells_library,library_price,sells_bundle,bundle_price', 'classroomSession:id,title,scheduled_at,extra_price_dzd', 'cohort.teacher:id,name,teacher_id',
            'cohort.institution:id,name', 'course:id,title,price,teacher_id,institution_id', 'course.teacher:id,name,teacher_id', 'course.institution:id,name']);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->poll('20s')
            ->groups([self::teacherGroup()])
            ->defaultGroup('teacher')
            ->paginated([10, 25, 50, 100])
            ->defaultPaginationPageOption(25)
            ->columns([
                TextColumn::make('order_number')->label('الطلب')->searchable()->copyable()
                    ->description(fn (Order $r) => $r->tx_reference ? "مرجع: {$r->tx_reference}" : null),
                TextColumn::make('user.name')->label('التلميذ')->searchable(),
                // The teacher right under the cohort: many cohorts have the same name.
                TextColumn::make('cohort.name')->label('الفوج والأستاذ')->placeholder('—')->limit(30)
                    ->getStateUsing(fn (Order $r) => $r->productTitle())
                    ->tooltip(fn (Order $r) => $r->productTitle())
                    ->description(fn (Order $r) => collect([self::teacherLabel($r->taughtBy()), $r->institution()?->name])->filter()->implode('، ') ?: null)
                    ->searchable(query: fn (Builder $query, string $search) => $query
                        ->orWhereHas('cohort', fn (Builder $q) => $q->whereRaw('lower(name) like ?', ['%' . mb_strtolower($search) . '%']))
                        ->orWhereRaw(Order::TEACHER_ID_SQL . ' in (select id from users where lower(name) like ?)', ['%' . mb_strtolower($search) . '%'])),
                TextColumn::make('package_type')->label('ماذا اشترى')->badge()
                    ->formatStateUsing(fn (Order $r) => $r->productLabel())
                    ->color(fn ($state) => self::PRODUCT_COLORS[$state] ?? 'gray')
                    // An extra session is worth nothing once it is over: its time is shown to review it first.
                    ->description(fn (Order $r) => $r->classroomSession?->scheduled_at?->copy()->timezone('Africa/Algiers')->format('m-d H:i')),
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
                SelectFilter::make('package_type')->label('ماذا اشترى')->options(Order::PRODUCT_LABELS),
                SelectFilter::make('institution')->label('المدرسة أو الأكاديمية')->searchable()
                    ->options(fn () => Institution::orderBy('name')->pluck('name', 'id')->all())
                    ->query(fn (Builder $query, array $data) => filled($data['value'] ?? null)
                        ? $query->where(fn (Builder $q) => $q
                            ->whereHas('cohort', fn (Builder $c) => $c->where('institution_id', $data['value']))
                            ->orWhereHas('course', fn (Builder $c) => $c->where('institution_id', $data['value'])))
                        : $query),
                SelectFilter::make('teacher')->label('الأستاذ')->searchable()
                    ->options(fn () => User::whereRaw('id in (select distinct ' . Order::TEACHER_ID_SQL . ' from orders)')
                        ->orderBy('name')->get(['id', 'name', 'teacher_id'])
                        ->mapWithKeys(fn (User $t) => [$t->id => self::teacherLabel($t)])->all())
                    ->query(fn (Builder $query, array $data) => filled($data['value'] ?? null) ? $query->forTeacher((int) $data['value']) : $query),
                SelectFilter::make('cohort_id')->label('الفوج')->searchable()
                    // Two teachers may give their cohorts the same name.
                    ->options(fn () => StudyCohort::whereIn('id', Order::whereNotNull('cohort_id')->select('cohort_id'))
                        ->with('teacher:id,name,teacher_id')->orderBy('name')->get(['id', 'name', 'teacher_id'])
                        ->mapWithKeys(fn (StudyCohort $c) => [$c->id => $c->name . ($c->teacher ? ' (' . self::teacherLabel($c->teacher) . ')' : '')])->all()),
            ])
            ->recordActions([
                ViewAction::make()->label('مراجعة'),
                self::approveAction(),
                self::rejectAction(),
            ]);
    }

    /** The teacher's name, with their number when another teacher has the same name. */
    private static function teacherLabel(?User $teacher): ?string
    {
        if (! $teacher) {
            return null;
        }
        $shared = once(fn () => User::where('role', 'teacher')->groupBy('name')->havingRaw('count(*) > 1')->pluck('name')->flip());

        return $shared->has($teacher->name) ? $teacher->name . ' · ' . ($teacher->teacher_id ?: "#{$teacher->id}") : $teacher->name;
    }

    /** One block per teacher, by account and not by name, with what still waits for a decision. */
    private static function teacherGroup(): Group
    {
        $waiting = null;

        return Group::make('teacher')
            ->label('الأستاذ')
            ->titlePrefixedWithLabel(false)
            ->collapsible()
            ->getKeyFromRecordUsing(fn (Order $record) => (string) ($record->taughtBy()?->id ?? 0))
            ->getTitleFromRecordUsing(fn (Order $record) => self::teacherLabel($record->taughtBy()) ?? 'بلا أستاذ')
            ->getDescriptionFromRecordUsing(function (Order $record) use (&$waiting) {
                $waiting ??= Order::where('status', Order::STATUS_PENDING)->whereNotNull('receipt_image_path')
                    ->selectRaw(Order::TEACHER_ID_SQL . ' as teacher, count(*) as n, sum(amount) as total')
                    ->groupByRaw('1')->get()->keyBy(fn ($r) => (int) $r->teacher);
                $row = $waiting[$record->taughtBy()?->id ?? 0] ?? null;

                return $row ? "بانتظار المراجعة: {$row->n} بمجموع " . AdminFormat::dzd($row->total) : 'لا شيء بانتظار المراجعة';
            })
            ->orderQueryUsing(fn (Builder $query, string $direction) => $query
                ->orderByRaw('(select name from users where users.id = ' . Order::TEACHER_ID_SQL . ') ' . ($direction === 'desc' ? 'desc' : 'asc'))
                ->orderByRaw(Order::TEACHER_ID_SQL))
            ->scopeQueryByKeyUsing(fn (Builder $query, ?string $key) => (int) $key > 0
                ? $query->forTeacher((int) $key)
                : $query->whereRaw(Order::TEACHER_ID_SQL . ' is null'));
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
                    TextEntry::make('product')->label('ماذا اشترى')->badge()
                        ->getStateUsing(fn (Order $r) => $r->productLabel())
                        ->color(fn (Order $r) => self::PRODUCT_COLORS[$r->package_type] ?? 'gray'),
                    TextEntry::make('expected')->label('سعره اليوم')->getStateUsing(fn (Order $r) => self::priceToday($r)),
                    TextEntry::make('shown_price')->label('السعر الذي رآه التلميذ')->color('danger')
                        ->getStateUsing(fn (Order $r) => AdminFormat::dzd($r->payment_metadata['shown_price'] ?? 0))
                        ->visible(fn (Order $r) => isset($r->payment_metadata['shown_price'])),
                    TextEntry::make('split')->label('القسمة')
                        ->getStateUsing(function (Order $r) {
                            $pricing = app(ReceiptReviewService::class)->pricingFor($r);

                            return $pricing
                                ? AdminFormat::dzd($pricing['teacher_net_amount']) . ' لـ ' . self::recipientName($r, $pricing) . '، و' . AdminFormat::dzd($pricing['platform_fee']) . ' للمنصة'
                                : '—';
                        }),
                    TextEntry::make('user.name')->label('التلميذ'),
                    TextEntry::make('user.student_id')->label('رقم التلميذ')->placeholder('—'),
                    TextEntry::make('cohort_name')->label('الفوج أو الدورة')->placeholder('—')
                        ->getStateUsing(fn (Order $r) => $r->productTitle()),
                    TextEntry::make('session_time')->label('موعد الحصة الإضافية')
                        ->getStateUsing(fn (Order $r) => $r->classroomSession?->scheduled_at?->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i'))
                        ->visible(fn (Order $r) => $r->classroomSession !== null),
                    TextEntry::make('teacher')->label('الأستاذ')->placeholder('—')
                        ->getStateUsing(fn (Order $r) => $r->taughtBy()?->name),
                    TextEntry::make('institution')->label('المدرسة أو الأكاديمية')
                        ->getStateUsing(fn (Order $r) => $r->institution()?->name)
                        ->visible(fn (Order $r) => $r->institution() !== null),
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

    /** Price of the same product now; the order keeps the one it was sent with. */
    private static function priceToday(Order $order): string
    {
        $price = match (true) {
            $order->package_type === Order::PRODUCT_EXTRA_SESSION => $order->classroomSession?->extra_price_dzd,
            $order->cohort !== null => $order->cohort->priceOf((string) $order->package_type),
            default => $order->course?->price,
        };

        return $price === null ? 'لم يعد يُباع' : AdminFormat::dzd($price);
    }

    /** Who receives the money: fixed when the receipt was sent. */
    private static function recipientName(Order $order, array $pricing): string
    {
        $institution = $order->institution();
        if ($institution && ($pricing['institution_id'] ?? $institution->id) === $institution->id) {
            return "«{$institution->name}»";
        }

        return self::teacherLabel($order->taughtBy()) ?? 'الأستاذ';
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
            ->schema(fn (Order $record) => app(ReceiptReviewService::class)->approvedDuplicateOf($record)
                ? [UserActions::reasonField('هذا الوصل قُبل من قبل. لماذا تقبله مرة ثانية؟')]
                : [])
            ->modalHeading('قبول الوصل')
            ->modalDescription(fn (Order $record) => self::hasDuplicate($record)
                ? '⚠️ هذا الوصل يشبه وصلاً آخر (نفس الصورة أو رقم العملية). تأكد قبل القبول.'
                : "سيُفتح للتلميذ: {$record->productLabel()}، «{$record->productTitle()}»، وتُحتسب المستحقات.")
            ->action(fn (Order $record, array $data) => RunsAdminActions::run(
                fn () => app(ReceiptReviewService::class)->approve($record, static::staff(), $data['reason'] ?? null),
                'تم قبول الوصل.'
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
