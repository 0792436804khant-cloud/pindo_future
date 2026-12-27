<?php

namespace App\Filament\Resources\Receipts;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Filament\Resources\Subscriptions\SubscriptionResource;
use App\Filament\Resources\SupportCases\SupportCaseResource;
use App\Models\CohortMember;
use App\Models\Institution;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\User;
use App\Services\Admin\ReceiptReviewService;
use App\Services\Payments\PlatformAccount;
use App\Services\Payments\ReceiptChecks;
use App\Services\Payments\ReceiptQueue;
use App\Support\CohortNumber;
use App\Support\PostalAccount;
use BackedEnum;
use Closure;
use Filament\Actions\Action;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Checkbox;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Infolists\Components\ImageEntry;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Enums\Width;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Grouping\Group;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Support\Collection;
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
        $n = self::counts()['waiting'];

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return self::counts()['late'] > 0 ? 'danger' : 'warning';
    }

    public static function getNavigationBadgeTooltip(): ?string
    {
        $late = self::counts()['late'];

        return $late > 0 ? "تجاوزت مهلتها: {$late}" : null;
    }

    /** @return array{waiting: int, late: int} */
    private static function counts(): array
    {
        return once(fn () => app(ReceiptQueue::class)->counts());
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['user:id,name,email,phone,student_id,wilaya,academic_level,stream,created_at', 'cohort:id,name,subject,academic_level,max_students,enrolled_count,teacher_id,institution_id,sells_live,live_sessions_price,sells_library,library_price,sells_bundle,bundle_price', 'classroomSession:id,title,scheduled_at,extra_price_dzd', 'cohort.teacher:id,name,teacher_id,phone',
            'cohort.institution:id,name', 'course:id,title,price,teacher_id,institution_id', 'course.teacher:id,name,teacher_id,phone', 'course.institution:id,name']);
    }

    public static function table(Table $table): Table
    {
        return $table
            // The nearest deadline first: the oldest receipts, and extra sessions about to start.
            ->defaultSort('review_due_at')
            ->poll('20s')
            ->groups([self::cohortGroup(), self::teacherGroup(), self::offerGroup()])
            ->defaultGroup('cohort')
            ->paginated([10, 25, 50, 100])
            ->defaultPaginationPageOption(25)
            ->columns([
                TextColumn::make('order_number')->label('الطلب')->searchable()->copyable()
                    ->description(fn (Order $r) => $r->tx_reference ? "مرجع: {$r->tx_reference}" : null),
                TextColumn::make('user.name')->label('التلميذ')->searchable()
                    ->description(fn (Order $r) => $r->user?->phone),
                // The teacher right under the cohort: many cohorts have the same name.
                TextColumn::make('cohort.name')->label('الفوج والأستاذ')->placeholder('—')->limit(40)
                    ->getStateUsing(fn (Order $r) => $r->cohort && ! $r->classroomSession ? self::placeLabel($r) : $r->productTitle())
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
                TextColumn::make('amount')->label('السعر')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->sortable(),
                TextColumn::make('paid_amount')->label('المدفوع')->placeholder('لم يُكتب')->weight('bold')
                    ->getStateUsing(fn (Order $r) => $r->receivedAmount() === null ? null : AdminFormat::dzd($r->receivedAmount()))
                    ->color(fn (Order $r) => self::amountColor($r))
                    ->description(fn (Order $r) => self::amountVerdict($r)),
                IconColumn::make('problems')->label('تنبيه')->boolean()
                    ->getStateUsing(fn (Order $r) => self::problems($r) !== [])
                    ->trueIcon(Heroicon::OutlinedExclamationTriangle)->trueColor('danger')->falseIcon(Heroicon::OutlinedCheckCircle)->falseColor('gray')
                    ->tooltip(fn (Order $r) => collect(self::problems($r))->implode("\n") ?: null),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                    ->color(fn ($state) => match ($state) { 'completed' => 'success', 'pending' => 'warning', 'failed' => 'danger', default => 'gray' }),
                TextColumn::make('review_due_at')->label('الوقت الباقي')->sortable()->badge()->placeholder('—')
                    ->getStateUsing(fn (Order $r) => $r->status === Order::STATUS_PENDING ? self::timeLeft($r) : null)
                    ->color(fn (Order $r) => self::timeColor($r))
                    ->description(fn (Order $r) => 'أُرسل ' . $r->created_at?->copy()->locale('ar')->diffForHumans()),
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
                // The answer is given on the review page only, with the picture and the figures in view.
                ViewAction::make()->label('مراجعة'),
            ]);
    }

    /** The teacher's name, with their number when another teacher has the same name. */
    public static function teacherLabel(?User $teacher): ?string
    {
        if (! $teacher) {
            return null;
        }
        $shared = once(fn () => User::where('role', 'teacher')->groupBy('name')->havingRaw('count(*) > 1')->pluck('name')->flip());

        return $shared->has($teacher->name) ? $teacher->name . ' · ' . ($teacher->teacher_id ?: "#{$teacher->id}") : $teacher->name;
    }

    /** "الفوج 4 من 5: name" (or the course), never the name alone: cohorts often share their names. */
    public static function placeLabel(Order $order): string
    {
        return match (true) {
            $order->cohort !== null => CohortNumber::label($order->cohort) . ": {$order->cohort->name}",
            $order->course !== null => "دورة: {$order->course->title}",
            default => 'فوج محذوف',
        };
    }

    /**
     * One block per cohort, the cohorts of a teacher one after the other, and inside a block the
     * receipts of the same offer together. The block says what still waits, offer by offer.
     */
    private static function cohortGroup(): Group
    {
        $waiting = null;

        return Group::make('cohort')
            ->label('الأستاذ والفوج')
            ->titlePrefixedWithLabel(false)
            ->collapsible()
            ->getKeyFromRecordUsing(fn (Order $record) => "{$record->cohort_id}-{$record->course_id}")
            ->getTitleFromRecordUsing(fn (Order $record) => (self::teacherLabel($record->taughtBy()) ?? 'بلا أستاذ') . ' ← ' . self::placeLabel($record))
            ->getDescriptionFromRecordUsing(function (Order $record) use (&$waiting) {
                $waiting ??= Order::awaitingReview()
                    ->selectRaw('cohort_id, course_id, package_type, amount, count(*) as n')
                    ->groupBy('cohort_id', 'course_id', 'package_type', 'amount')->orderBy('package_type')->orderBy('amount')->toBase()->get()
                    ->groupBy(fn ($row) => "{$row->cohort_id}-{$row->course_id}");

                return self::waitingText($waiting["{$record->cohort_id}-{$record->course_id}"] ?? collect());
            })
            ->orderQueryUsing(fn (Builder $query, string $direction) => self::orderByTeacher($query, $direction)
                ->orderBy('cohort_id')->orderBy('course_id')->orderBy('package_type')->orderBy('amount'))
            ->scopeQueryByKeyUsing(function (Builder $query, ?string $key) {
                [$cohort, $course] = array_pad(explode('-', (string) $key), 2, '');

                return $query->where('cohort_id', $cohort ?: null)->where('course_id', $course ?: null);
            });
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
                $waiting ??= Order::awaitingReview()
                    ->selectRaw(Order::TEACHER_ID_SQL . ' as teacher, package_type, amount, count(*) as n')
                    ->groupByRaw('1, package_type, amount')->orderBy('package_type')->orderBy('amount')->toBase()->get()
                    ->groupBy(fn ($row) => (int) $row->teacher);

                return self::waitingText($waiting[$record->taughtBy()?->id ?? 0] ?? collect());
            })
            ->orderQueryUsing(fn (Builder $query, string $direction) => self::orderByTeacher($query, $direction))
            ->scopeQueryByKeyUsing(fn (Builder $query, ?string $key) => (int) $key > 0
                ? $query->forTeacher((int) $key)
                : $query->whereRaw(Order::TEACHER_ID_SQL . ' is null'));
    }

    private static function offerGroup(): Group
    {
        return Group::make('offer')
            ->label('الباقة والسعر')
            ->titlePrefixedWithLabel(false)
            ->collapsible()
            ->getKeyFromRecordUsing(fn (Order $record) => "{$record->package_type}-{$record->amount}")
            ->getTitleFromRecordUsing(fn (Order $record) => $record->productLabel() . ': ' . AdminFormat::dzd($record->amount))
            ->orderQueryUsing(fn (Builder $query, string $direction) => $query->orderBy('package_type', $direction)->orderBy('amount', $direction))
            ->scopeQueryByKeyUsing(function (Builder $query, ?string $key) {
                [$package, $amount] = array_pad(explode('-', (string) $key), 2, '');

                return $query->where('package_type', $package ?: null)->where('amount', (float) $amount);
            });
    }

    private static function orderByTeacher(Builder $query, string $direction): Builder
    {
        return $query
            ->orderByRaw('(select name from users where users.id = ' . Order::TEACHER_ID_SQL . ') ' . ($direction === 'desc' ? 'desc' : 'asc'))
            ->orderByRaw(Order::TEACHER_ID_SQL);
    }

    /** @param Collection<int, object{package_type: ?string, amount: mixed, n: int}> $rows */
    private static function waitingText(Collection $rows): string
    {
        if ($rows->isEmpty()) {
            return 'لا شيء بانتظار المراجعة';
        }
        $offers = $rows->map(fn ($row) => (Order::PRODUCT_LABELS[$row->package_type] ?? 'اشتراك') . ' بسعر ' . AdminFormat::dzd($row->amount) . " ({$row->n})");

        return "بانتظار المراجعة: {$rows->sum('n')}. " . $offers->implode(' · ');
    }

    /** What was paid against the price: "كامل", "ناقص 500 دج", "زائد 100 دج". */
    private static function amountVerdict(Order $order): ?string
    {
        $received = $order->receivedAmount();
        if ($received === null) {
            return null;
        }
        $missing = $order->missingFrom($received);
        $extra = $received - (float) $order->amount;

        return match (true) {
            $missing > 0 => 'ناقص ' . AdminFormat::dzd($missing),
            $extra >= 1 => 'زائد ' . AdminFormat::dzd($extra),
            default => 'المبلغ كامل',
        };
    }

    private static function amountColor(Order $order): string
    {
        return match (true) {
            $order->receivedAmount() === null => 'gray',
            $order->missingFrom($order->receivedAmount()) > 0 => 'danger',
            default => 'success',
        };
    }

    /** @return list<string> every offer of the cohort with its price; the one that was chosen is marked */
    private static function offersOf(Order $order): array
    {
        return collect(StudyCohort::PACKAGES)
            ->filter(fn (string $package) => $order->cohort?->sellsPackage($package))
            ->map(fn (string $package) => ($package === $order->package_type ? '✔ ' : '') . Order::PRODUCT_LABELS[$package] . ': ' . AdminFormat::dzd($order->cohort->priceOf($package)))
            ->values()->all();
    }

    private static function memberState(Order $order): ?string
    {
        $member = $order->cohort_id ? CohortMember::where('cohort_id', $order->cohort_id)->where('student_id', $order->user_id)->first() : null;

        return $member ? SubscriptionResource::stateLabel($member) . ($member->status === 'active' ? '، ' . SubscriptionResource::accessLabel($member) : '') : null;
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('تأكد من هذا قبل القبول')->columnSpanFull()
                ->icon(Heroicon::OutlinedExclamationTriangle)->iconColor('danger')
                ->visible(fn (Order $r) => self::checks($r, ReceiptChecks::PROBLEM) !== [])
                ->schema([
                    TextEntry::make('problems')->hiddenLabel()->color('danger')->weight('bold')->bulleted()
                        ->getStateUsing(fn (Order $r) => self::checks($r, ReceiptChecks::PROBLEM)),
                ]),
            Section::make('للعلم')->columnSpanFull()
                ->icon(Heroicon::OutlinedInformationCircle)->iconColor('info')
                ->visible(fn (Order $r) => self::checks($r, ReceiptChecks::NOTICE) !== [])
                ->schema([
                    TextEntry::make('notices')->hiddenLabel()->bulleted()
                        ->getStateUsing(fn (Order $r) => self::checks($r, ReceiptChecks::NOTICE)),
                ]),
            Section::make('على هذا الوصل شكوى مفتوحة')->columnSpanFull()
                ->icon(Heroicon::OutlinedLifebuoy)->iconColor('warning')
                ->visible(fn (Order $r) => $r->openCase !== null)
                ->schema([
                    TextEntry::make('case')->hiddenLabel()->weight('bold')
                        ->getStateUsing(fn (Order $r) => "{$r->openCase->reasonLabel()}. افتحها للرد أو القبول أو إرجاع المال.")
                        ->url(fn (Order $r) => SupportCaseResource::getUrl('view', ['record' => $r->openCase])),
                ]),
            Section::make('ماذا اختار وكم دفع')->columnSpanFull()->columns(4)->schema([
                TextEntry::make('chosen')->label('الباقة التي اختارها')->badge()->size('lg')
                    ->getStateUsing(fn (Order $r) => $r->productLabel())
                    ->color(fn (Order $r) => self::PRODUCT_COLORS[$r->package_type] ?? 'gray'),
                TextEntry::make('due')->label('سعرها')->weight('bold')->size('lg')
                    ->getStateUsing(fn (Order $r) => AdminFormat::dzd($r->amount)),
                TextEntry::make('received')->label('المبلغ الذي أرسله')->weight('bold')->size('lg')->placeholder('لم يُكتب: اقرأه من الصورة')
                    ->getStateUsing(fn (Order $r) => $r->receivedAmount() === null ? null : AdminFormat::dzd($r->receivedAmount()))
                    ->color(fn (Order $r) => self::amountColor($r)),
                TextEntry::make('verdict')->label('النتيجة')->badge()->size('lg')->placeholder('قارن بالصورة')
                    ->getStateUsing(fn (Order $r) => self::amountVerdict($r))
                    ->color(fn (Order $r) => self::amountColor($r)),
            ]),
            Grid::make(2)->columnSpanFull()->schema([
                Section::make('التلميذ')->columnSpan(1)->columns(2)->schema([
                    TextEntry::make('user.name')->label('الاسم')->weight('bold'),
                    TextEntry::make('user.student_id')->label('رقم التلميذ')->placeholder('—')->copyable(),
                    TextEntry::make('user.phone')->label('الهاتف')->placeholder('—')->copyable(),
                    TextEntry::make('user.email')->label('البريد')->placeholder('—'),
                    TextEntry::make('user.wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state))->placeholder('—'),
                    TextEntry::make('level')->label('المستوى والشعبة')->placeholder('—')
                        ->getStateUsing(fn (Order $r) => collect([$r->user?->academic_level, $r->user?->stream])->filter()->implode('، ') ?: null),
                    TextEntry::make('guardians')->label('الولي')->placeholder('غير مرتبط')
                        ->getStateUsing(fn (Order $r) => $r->user?->guardians->map(fn (User $g) => collect([$g->name, $g->phone])->filter()->implode(' · '))->all()),
                    TextEntry::make('member')->label('اشتراكه الآن في هذا الفوج')->placeholder('ليس عضواً')
                        ->getStateUsing(fn (Order $r) => self::memberState($r)),
                ]),
                Section::make('الأستاذ والفوج')->columnSpan(1)->columns(2)->schema([
                    TextEntry::make('teacher')->label('الأستاذ')->placeholder('—')->weight('bold')
                        ->getStateUsing(fn (Order $r) => self::teacherLabel($r->taughtBy())),
                    TextEntry::make('teacher_phone')->label('هاتف الأستاذ')->placeholder('—')
                        ->getStateUsing(fn (Order $r) => $r->taughtBy()?->phone),
                    TextEntry::make('place')->label('الفوج')->weight('bold')->columnSpanFull()
                        ->getStateUsing(fn (Order $r) => self::placeLabel($r)),
                    TextEntry::make('subject')->label('المادة والمستوى')->placeholder('—')
                        ->getStateUsing(fn (Order $r) => collect([$r->cohort?->subject, $r->cohort?->academic_level])->filter()->implode('، ') ?: null),
                    TextEntry::make('institution')->label('المدرسة أو الأكاديمية')
                        ->getStateUsing(fn (Order $r) => $r->institution()?->name)
                        ->visible(fn (Order $r) => $r->institution() !== null),
                    TextEntry::make('session_time')->label('موعد الحصة الإضافية')
                        ->getStateUsing(fn (Order $r) => $r->classroomSession?->title . '، ' . $r->classroomSession?->scheduled_at?->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i'))
                        ->visible(fn (Order $r) => $r->classroomSession !== null),
                    TextEntry::make('offers')->label('عروض هذا الفوج اليوم')->listWithLineBreaks()->placeholder('—')
                        ->getStateUsing(fn (Order $r) => self::offersOf($r)),
                    TextEntry::make('seats')->label('المقاعد')
                        ->getStateUsing(fn (Order $r) => "{$r->cohort->enrolled_count} من {$r->cohort->max_students}")
                        ->visible(fn (Order $r) => $r->cohort !== null),
                ]),
                Section::make('صورة الوصل')->columnSpan(1)->schema([
                    ImageEntry::make('receipt')->hiddenLabel()
                        ->getStateUsing(fn (Order $r) => $r->receiptViewUrl())
                        ->imageHeight(520)
                        ->extraImgAttributes(['style' => 'object-fit:contain;width:100%', 'loading' => 'lazy'])
                        ->url(fn (Order $r) => $r->receiptViewUrl(), shouldOpenInNewTab: true)
                        ->placeholder('لا توجد صورة'),
                ]),
                Section::make('قارن بالصورة')->columnSpan(1)->columns(2)
                    ->description('ما كتبه التلميذ من وصله. يجب أن يطابق الصورة وحساب المنصة.')
                    ->schema([
                        TextEntry::make('sender_account')->label('حساب المرسل')->placeholder('لم يُكتب')->copyable()
                            ->formatStateUsing(fn (string $state) => self::ltr(PostalAccount::format($state)))
                            ->helperText(fn (Order $r) => match (true) {
                                $r->sender_account === null, $r->sender_ccp === null => null,
                                strlen($r->sender_account) === 20 => 'CCP: ' . $r->sender_ccp,
                                default => 'RIP: ' . self::ltr(PostalAccount::format(PostalAccount::ripOf($r->sender_ccp))),
                            }),
                        TextEntry::make('sender_name')->label('اسم المرسل')->placeholder('لم يُكتب'),
                        TextEntry::make('tx_reference')->label('رقم العملية')->placeholder('لم يُكتب')->copyable(),
                        TextEntry::make('transfer_date')->label('تاريخ التحويل')->placeholder('لم يُكتب')->date('Y-m-d'),
                        TextEntry::make('destination_account')->label('الحساب الذي عُرض عليه ليدفع إليه')->placeholder('نسخة قديمة من التطبيق')
                            ->formatStateUsing(fn (string $state) => self::ltr(PostalAccount::format($state)))
                            ->color(fn (Order $r) => $r->destination_account !== null && $r->destination_account !== app(PlatformAccount::class)->rip() ? 'danger' : null),
                        TextEntry::make('payment_method')->label('طريقة الدفع'),
                    ]),
                Section::make('تفاصيل الطلب')->columnSpanFull()->columns(3)->schema([
                    TextEntry::make('order_number')->label('رقم الطلب')->copyable(),
                    TextEntry::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state),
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
                    TextEntry::make('created_at')->label('تاريخ الإرسال')->dateTime('Y-m-d H:i', 'Africa/Algiers'),
                    TextEntry::make('verified_amount')->label('المبلغ الذي قرأه المراجع')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))
                        ->visible(fn (Order $r) => $r->verified_amount !== null),
                    TextEntry::make('credited_days')->label('أيام أُضيفت عن التأخير')->visible(fn (Order $r) => $r->credited_days > 0),
                    TextEntry::make('refunded_amount')->label('مبلغ أُرجع للتلميذ')->formatStateUsing(fn ($state) => AdminFormat::dzd($state))->color('danger')
                        ->visible(fn (Order $r) => (float) $r->refunded_amount > 0),
                    TextEntry::make('rejection_reason')->label('سبب الرفض')->visible(fn (Order $r) => filled($r->rejection_reason)),
                ]),
            ]),
            Section::make('كل ما دفعه هذا التلميذ')->columnSpanFull()->collapsible()
                ->visible(fn (Order $r) => self::otherOrders($r)->isNotEmpty())
                ->schema([
                    RepeatableEntry::make('history')->hiddenLabel()->columns(6)
                        ->getStateUsing(fn (Order $r) => self::otherOrders($r)->map(fn (Order $o) => [
                            'date' => $o->created_at?->format('Y-m-d'),
                            'what' => $o->productLabel(),
                            'where' => (self::teacherLabel($o->taughtBy()) ?? '—') . ' ← ' . self::placeLabel($o),
                            'price' => AdminFormat::dzd($o->amount),
                            'account' => $o->sender_account ? self::ltr(PostalAccount::format($o->sender_account)) : '—',
                            'status' => self::STATUSES[$o->status] ?? $o->status,
                        ])->all())
                        ->schema([
                            TextEntry::make('date')->label('التاريخ'),
                            TextEntry::make('what')->label('الباقة'),
                            TextEntry::make('where')->label('الأستاذ والفوج'),
                            TextEntry::make('price')->label('السعر'),
                            TextEntry::make('account')->label('دفع من حساب'),
                            TextEntry::make('status')->label('الحالة')->badge(),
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
                                'match' => app(ReceiptReviewService::class)->matchLabel($r, $o),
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

    /** @return Collection<int, Order> */
    private static function otherOrders(Order $order): Collection
    {
        return self::cached($order, 'others', fn () => static::getEloquentQuery()->where('user_id', $order->user_id)->whereKeyNot($order->id)->latest('id')->limit(10)->get());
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

    private static function hasDuplicate(Order $order): bool
    {
        return self::cached($order, 'duplicate', fn () => app(ReceiptReviewService::class)->duplicatesOf($order)->isNotEmpty());
    }

    /** @return list<string> */
    private static function problems(Order $order): array
    {
        return self::cached($order, 'problems', fn () => array_column(app(ReceiptChecks::class)->problems($order), 'text'));
    }

    /** @return list<string> */
    private static function checks(Order $order, string $level): array
    {
        $all = self::cached($order, 'checks', fn () => app(ReceiptChecks::class)->all($order));

        return array_column(array_filter($all, fn (array $check) => $check['level'] === $level), 'text');
    }

    /** The table asks for the same answer several times per row; it lives as long as the row does. */
    private static function cached(Order $order, string $what, Closure $answer): mixed
    {
        static $answers = new \WeakMap;
        $answers[$order] ??= [];
        if (! array_key_exists($what, $answers[$order])) {
            $answers[$order] = $answers[$order] + [$what => $answer()];
        }

        return $answers[$order][$what];
    }

    public static function timeLeft(Order $order): ?string
    {
        if (! $order->review_due_at) {
            return null;
        }
        $minutes = (int) now()->diffInMinutes($order->review_due_at);
        $time = abs($minutes) >= 60 ? intdiv(abs($minutes), 60) . ' سا ' . (abs($minutes) % 60) . ' د' : abs($minutes) . ' د';

        return $order->isLate() ? "متأخر {$time}" : "بقي {$time}";
    }

    private static function timeColor(Order $order): string
    {
        return match (true) {
            $order->isLate() => 'danger',
            $order->review_due_at !== null && now()->diffInMinutes($order->review_due_at) < 240 => 'warning',
            default => 'gray',
        };
    }

    /** Keeps the groups of an account number in their order inside Arabic text. */
    private static function ltr(string $number): string
    {
        return "\u{2066}{$number}\u{2069}";
    }

    /** On the review page the next receipt opens by itself; from the list, the list stays. */
    private static function openNext(bool $done, Order $order, mixed $page): void
    {
        if ($done && $page instanceof Pages\ViewReceipt) {
            $next = app(ReceiptQueue::class)->next($order);
            $page->redirect($next ? static::getUrl('view', ['record' => $next]) : static::getUrl('index'));
        }
    }

    public static function approveAction(): Action
    {
        return Action::make('approveReceipt')
            ->label('قبول')
            ->icon(Heroicon::OutlinedCheckCircle)
            ->color('success')
            ->visible(fn (Order $record) => $record->status === Order::STATUS_PENDING && static::allows('receipts.approve'))
            ->modalHeading(fn (Order $record) => "قبول وصل {$record->user?->name}")
            ->modalDescription(fn (Order $record) => self::problems($record) !== []
                ? '⚠️ ' . implode(' ', self::problems($record))
                : "سيُفتح للتلميذ: {$record->productLabel()}، «{$record->productTitle()}»، وتُحتسب المستحقات.")
            ->modalWidth(Width::FiveExtraLarge)
            ->modalSubmitActionLabel('كل شيء مطابق، اقبل')
            ->schema(fn (Order $record) => self::approvalSchema($record))
            ->action(fn (Order $record, array $data, $livewire) => self::openNext(RunsAdminActions::run(
                fn () => app(ReceiptReviewService::class)->approve($record, static::staff(), $data['reason'] ?? null, null, (float) $data['received']),
                "تم قبول وصل {$record->user?->name}."
            ), $record, $livewire));
    }

    /**
     * Accepting means having compared: the reviewer types the amount read on the picture (never
     * filled in for them) and confirms the account. A smaller amount than the price is refused.
     */
    public static function approvalSchema(Order $order): array
    {
        $due = AdminFormat::dzd($order->amount);

        return [
            Grid::make(2)->schema([
                ImageEntry::make('picture')->hiddenLabel()->state($order->receiptViewUrl())->imageHeight(420)
                    ->extraImgAttributes(['style' => 'object-fit:contain;width:100%'])
                    ->url($order->receiptViewUrl(), shouldOpenInNewTab: true)->placeholder('لا توجد صورة'),
                Grid::make(1)->schema(array_values(array_filter([
                    TextInput::make('received')->label('المبلغ المكتوب في صورة الوصل (دج)')
                        ->helperText("سعر {$order->productLabel()}: {$due}. اكتب ما تراه في الصورة، لا السعر.")
                        ->required()->numeric()->minValue(0)->maxValue(10000000)
                        ->rule(fn () => function (string $attribute, mixed $value, Closure $fail) use ($order, $due) {
                            if ($missing = $order->missingFrom((float) $value)) {
                                $fail('المبلغ ناقص ' . AdminFormat::dzd($missing) . " عن السعر {$due}. ارفض الوصل، ولا يُفتح الاشتراك.");
                            }
                        }),
                    $order->sender_account
                        ? Checkbox::make('account_ok')->accepted()
                            ->label('الحساب المرسل في الصورة هو نفسه الذي كتبه التلميذ: ' . self::ltr(PostalAccount::format($order->sender_account)))
                            ->helperText(collect([$order->sender_ccp ? "CCP: {$order->sender_ccp}" : null, $order->sender_name])->filter()->implode(' · '))
                            ->validationMessages(['accepted' => 'قارن رقم الحساب بالصورة ثم أكّد.'])
                        : null,
                    Checkbox::make('arrived')->accepted()->label('وصلت هذه الدفعة إلى حساب المنصة')
                        ->validationMessages(['accepted' => 'تأكد من وصول المال ثم أكّد.']),
                    app(ReceiptReviewService::class)->approvedDuplicateOf($order)
                        ? UserActions::reasonField('هذا الوصل قُبل من قبل. لماذا تقبله مرة ثانية؟')
                        : null,
                ]))),
            ]),
        ];
    }

    public static function rejectAction(): Action
    {
        return Action::make('rejectReceipt')
            ->label('رفض')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (Order $record) => $record->status === Order::STATUS_PENDING && static::allows('receipts.approve'))
            ->schema([
                Select::make('preset')->label('سبب جاهز')->options(fn (Order $record) => ($record->missingFrom($record->receivedAmount()) > 0 ? [
                    'المبلغ ناقص: السعر ' . AdminFormat::dzd($record->amount) . ' ودفعت ' . AdminFormat::dzd($record->receivedAmount()) . '. أرسل وصلاً بالمبلغ كاملاً، أو اطلب استرجاع ما دفعته بزر «لدي مشكلة».' => 'المبلغ ناقص',
                ] : []) + [
                    'الوصل غير واضح.' => 'غير واضح',
                    'المبلغ في الوصل لا يطابق سعر الباقة.' => 'المبلغ غير مطابق',
                    'رقم حساب المرسل الذي كتبته لا يطابق الوصل.' => 'حساب المرسل غير مطابق',
                    'المال لم يُرسل إلى حساب المنصة.' => 'أُرسل إلى حساب آخر',
                    'هذا الوصل مستعمل في طلب سابق.' => 'وصل مكرر',
                    'لم نجد هذه العملية في حساب المنصة.' => 'العملية غير موجودة',
                ])->live()->afterStateUpdated(fn ($state, $set) => $set('reason', $state)),
                UserActions::reasonField('السبب الذي سيصل للتلميذ'),
            ])
            ->action(fn (Order $record, array $data, $livewire) => self::openNext(RunsAdminActions::run(
                fn () => app(ReceiptReviewService::class)->reject($record, $data['reason'], static::staff()),
                "تم رفض وصل {$record->user?->name} وإشعاره."
            ), $record, $livewire));
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListReceipts::route('/'),
            'view' => Pages\ViewReceipt::route('/{record}'),
        ];
    }
}
