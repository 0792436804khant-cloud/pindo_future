<?php

namespace App\Filament\Resources\ContentReports;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\AdminAuditLog;
use App\Models\ContentReport;
use App\Models\User;
use App\Services\Admin\StaffScopeService;
use App\Services\Support\ContentReportService;
use BackedEnum;
use Closure;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Radio;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Infolists\Components\ViewEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Grid;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** User reports (messages, behaviour in class): one page per report with every tool to handle it. */
class ContentReportResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'content.moderate';

    protected static ?string $managePermission = null;

    protected static ?string $model = ContentReport::class;

    protected static ?string $slug = 'reports';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedFlag;

    protected static string | UnitEnum | null $navigationGroup = 'العمليات';

    protected static ?string $navigationLabel = 'البلاغات';

    protected static ?string $modelLabel = 'بلاغ';

    protected static ?string $pluralModelLabel = 'البلاغات';

    protected static ?int $navigationSort = 3;

    protected static bool $isGloballySearchable = false;

    public const STATUSES = [
        ContentReport::STATUS_NEW => 'جديد',
        ContentReport::STATUS_IN_PROGRESS => 'قيد المعالجة',
        ContentReport::STATUS_RESOLVED => 'انتهى: البلاغ صحيح',
        ContentReport::STATUS_DISMISSED => 'انتهى: غير مؤسس',
    ];

    private const COLORS = ['pending' => 'warning', 'in_progress' => 'info', 'resolved' => 'success', 'dismissed' => 'gray'];

    private const DONE = [
        'report.reporter_messaged' => 'راسل صاحب البلاغ',
        'report.message_deleted' => 'حذف الرسالة',
        'report.person_warned' => 'أنذر المُبلَّغ عنه',
        'report.person_set' => 'حدد المُبلَّغ عنه',
        'report.person_suspended' => 'جمّد الحساب',
        'report.person_reactivated' => 'أعاد تفعيل الحساب',
        'report.resolved' => 'أنهى البلاغ: صحيح',
        'report.dismissed' => 'أنهى البلاغ: غير مؤسس',
        'report.reopened' => 'أعاد فتح البلاغ',
    ];

    public static function getNavigationBadge(): ?string
    {
        $n = ContentReport::open()->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'danger';
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['reporter:id,name,role,email,phone', 'reportedUser:id,name,role,email,phone,suspended_at,suspension_reason',
            'classroomMessage', 'cohortChatMessage.cohort:id,name', 'classroomSession:id,title,scheduled_at,cohort_id']);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->recordUrl(fn (ContentReport $record) => static::getUrl('view', ['record' => $record]))
            ->columns([
                TextColumn::make('reason')->label('السبب')->badge()->color('danger')->formatStateUsing(fn (ContentReport $r) => $r->reasonLabel()),
                TextColumn::make('reportedUser.name')->label('المُبلَّغ عنه')->placeholder('غير محدد')->searchable()
                    ->description(fn (ContentReport $r) => $r->reportedUser?->isSuspended() ? 'حسابه مجمّد' : null),
                TextColumn::make('reporter.name')->label('المُبلِّغ')->placeholder('—'),
                TextColumn::make('what')->label('ما أُبلغ عنه')->limit(70)->placeholder('لم يكتب شيئاً')->wrap()
                    ->getStateUsing(fn (ContentReport $r) => $r->reported_text ?? $r->classroomMessage?->message ?? $r->details),
                TextColumn::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                    ->color(fn ($state) => self::COLORS[$state] ?? 'gray'),
                TextColumn::make('created_at')->label('منذ')->since()->sortable(),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->default('open')
                    ->options(['open' => 'كل المفتوحة'] + self::STATUSES)
                    ->query(fn (Builder $query, array $data) => match ($data['value'] ?? null) {
                        null, '' => $query,
                        'open' => $query->open(),
                        default => $query->where('status', $data['value']),
                    }),
            ])
            ->recordActions([
                ViewAction::make()
                    ->label(fn (ContentReport $record) => $record->isOpen() ? 'معالجة' : 'عرض')
                    ->icon(fn (ContentReport $record) => $record->isOpen() ? Heroicon::OutlinedWrenchScrewdriver : Heroicon::OutlinedEye),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(2)->columnSpanFull()->schema([
                Section::make('البلاغ')->columnSpan(1)->columns(2)->schema([
                    TextEntry::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                        ->color(fn ($state) => self::COLORS[$state] ?? 'gray'),
                    TextEntry::make('created_at')->label('أُرسل')->dateTime('Y-m-d H:i', 'Africa/Algiers'),
                    TextEntry::make('reason')->label('السبب')->badge()->color('danger')->formatStateUsing(fn (ContentReport $r) => $r->reasonLabel()),
                    TextEntry::make('place')->label('أين')->placeholder('غير محدد')->getStateUsing(fn (ContentReport $r) => self::place($r)),
                    TextEntry::make('details')->label('ما كتبه صاحب البلاغ')->columnSpanFull()->placeholder('لم يكتب شيئاً. اسأله بزر «مراسلة صاحب البلاغ».'),
                    TextEntry::make('text')->label('الرسالة المُبلَّغ عنها')->columnSpanFull()->color('danger')
                        ->getStateUsing(fn (ContentReport $r) => $r->reported_text ?? $r->classroomMessage?->message)
                        ->helperText(fn (ContentReport $r) => self::hasMessage($r) ? 'ما زالت ظاهرة في المحادثة.' : 'حُذفت من المحادثة، وبقي نصها هنا.')
                        ->visible(fn (ContentReport $r) => filled($r->reported_text ?? $r->classroomMessage?->message)),
                    TextEntry::make('resolution_note')->label('ملاحظة الإنهاء (داخلية)')->columnSpanFull()->visible(fn (ContentReport $r) => filled($r->resolution_note)),
                ]),
                Grid::make(1)->columnSpan(1)->schema([
                    Section::make('المُبلَّغ عنه')->columns(2)->schema([
                        TextEntry::make('reportedUser.name')->label('الاسم')->weight('bold')->placeholder('غير محدد. حدده بزر «تحديد المُبلَّغ عنه».')
                            ->helperText(fn (ContentReport $r) => $r->reportedUser ? (AdminFormat::ROLES[$r->reportedUser->role] ?? $r->reportedUser->role) : null),
                        TextEntry::make('account')->label('حسابه')->badge()->visible(fn (ContentReport $r) => $r->reportedUser !== null)
                            ->getStateUsing(fn (ContentReport $r) => $r->reportedUser->isSuspended() ? 'مجمّد' : 'نشط')
                            ->color(fn (ContentReport $r) => $r->reportedUser->isSuspended() ? 'danger' : 'success'),
                        TextEntry::make('reportedUser.phone')->label('الهاتف')->placeholder('—')->visible(fn (ContentReport $r) => $r->reportedUser !== null),
                        TextEntry::make('earlier')->label('بلاغات أخرى عليه')->visible(fn (ContentReport $r) => $r->reportedUser !== null)
                            ->getStateUsing(function (ContentReport $r) {
                                $others = ContentReport::where('reported_user_id', $r->reported_user_id)->whereKeyNot($r->id)->pluck('status');

                                return "{$others->count()}، منها صحيحة: " . $others->filter(fn ($s) => $s === ContentReport::STATUS_RESOLVED)->count();
                            }),
                    ]),
                    Section::make('صاحب البلاغ')->columns(2)->schema([
                        TextEntry::make('reporter.name')->label('الاسم')->placeholder('حساب محذوف')
                            ->helperText(fn (ContentReport $r) => $r->reporter ? (AdminFormat::ROLES[$r->reporter->role] ?? $r->reporter->role) : null),
                        TextEntry::make('sent')->label('بلاغاته السابقة')
                            ->getStateUsing(fn (ContentReport $r) => ContentReport::where('reporter_id', $r->reporter_id)->whereKeyNot($r->id)->count()),
                    ]),
                ]),
                Section::make('المحادثة مع صاحب البلاغ')->columnSpan(1)->schema([
                    ViewEntry::make('conversation')->hiddenLabel()->view('filament.components.case-conversation')
                        ->state(fn (ContentReport $r) => $r->messages()->with('sender:id,name')->get()),
                ]),
                Section::make('ما فُعل حتى الآن')->columnSpan(1)->schema([
                    RepeatableEntry::make('done')->hiddenLabel()->placeholder('لا شيء بعد.')->columns(3)
                        ->getStateUsing(fn (ContentReport $r) => AdminAuditLog::where('subject_type', 'ContentReport')->where('subject_id', $r->id)->orderBy('id')->get()
                            ->map(fn (AdminAuditLog $l) => ['what' => self::DONE[$l->action] ?? $l->action,
                                'who' => $l->actor_name . '، ' . $l->created_at?->copy()->timezone('Africa/Algiers')->format('m-d H:i'), 'why' => $l->reason])->all())
                        ->schema([
                            TextEntry::make('what')->hiddenLabel()->weight('bold'),
                            TextEntry::make('who')->hiddenLabel(),
                            TextEntry::make('why')->hiddenLabel()->placeholder('—'),
                        ]),
                ]),
            ]),
        ]);
    }

    private static function place(ContentReport $report): ?string
    {
        return match (true) {
            $report->cohortChatMessage?->cohort !== null => "محادثة الفوج «{$report->cohortChatMessage->cohort->name}»",
            $report->classroomSession !== null => "الحصة «{$report->classroomSession->title}»",
            default => null,
        };
    }

    private static function hasMessage(ContentReport $report): bool
    {
        return $report->classroom_message_id !== null || $report->cohort_chat_message_id !== null;
    }

    /** @return list<Action|ActionGroup> */
    public static function tools(): array
    {
        $service = fn () => app(ContentReportService::class);
        $hasPerson = fn (ContentReport $r) => $r->isOpen() && $r->reportedUser !== null && ! $r->reportedUser->isSuperAdmin();

        return [
            self::tool('messageReporter', 'مراسلة صاحب البلاغ', Heroicon::OutlinedChatBubbleLeftRight, 'primary',
                fn (ContentReport $r) => $r->isOpen() && $r->reporter !== null,
                [self::text('message', 'رسالتك (تصله في التطبيق)', 1)->placeholder('مثال: ماذا حدث بالضبط؟ ومتى؟')],
                fn (ContentReport $r, array $data) => $service()->messageReporter($r, static::staff(), $data['message']), 'أُرسلت رسالتك.'),

            ActionGroup::make([
                self::tool('deleteMessage', 'حذف الرسالة', Heroicon::OutlinedTrash, 'danger',
                    fn (ContentReport $r) => $r->isOpen() && self::hasMessage($r),
                    [UserActions::reasonField()],
                    fn (ContentReport $r, array $data) => $service()->deleteMessage($r, static::staff(), $data['reason']), 'حُذفت الرسالة، وبقي نصها في البلاغ.'),
                self::tool('warnPerson', 'إنذار المُبلَّغ عنه', Heroicon::OutlinedExclamationTriangle, 'warning', $hasPerson,
                    [self::text('text', 'نص الإنذار (يصله في التطبيق، ولا يُذكر من أبلغ عنه)')->default('وصلتنا ملاحظات حول سلوكك في المنصة. نرجو احترام الجميع، وتكرار ذلك يؤدي إلى تجميد حسابك.')],
                    fn (ContentReport $r, array $data) => $service()->warn($r, static::staff(), $data['text']), 'أُرسل الإنذار.'),
                self::tool('suspendPerson', 'تجميد الحساب', Heroicon::OutlinedLockClosed, 'danger',
                    fn (ContentReport $r) => $hasPerson($r) && ! $r->reportedUser->isSuspended() && static::allows('users.suspend'),
                    [UserActions::reasonField()],
                    fn (ContentReport $r, array $data) => $service()->suspendPerson($r, static::staff(), $data['reason']), 'جُمّد الحساب وأُخرج من كل الأجهزة.'),
                self::tool('reactivatePerson', 'إعادة تفعيل الحساب', Heroicon::OutlinedLockOpen, 'success',
                    fn (ContentReport $r) => $hasPerson($r) && $r->reportedUser->isSuspended() && static::allows('users.suspend'),
                    [UserActions::reasonField()],
                    fn (ContentReport $r, array $data) => $service()->reactivatePerson($r, static::staff(), $data['reason']), 'أُعيد تفعيل الحساب.'),
                self::tool('setPerson', 'تحديد المُبلَّغ عنه', Heroicon::OutlinedUserPlus, 'gray', fn (ContentReport $r) => $r->isOpen(),
                    [Select::make('user_id')->label('الشخص')->required()->searchable()
                        ->getSearchResultsUsing(fn (string $search) => self::findPeople($search))
                        ->getOptionLabelUsing(fn ($value) => User::find($value)?->name)],
                    fn (ContentReport $r, array $data) => $service()->setPerson($r, static::staff(), (int) $data['user_id']), 'حُدد المُبلَّغ عنه.'),
            ])->label('الأدوات')->icon(Heroicon::OutlinedWrenchScrewdriver)->color('warning')->button(),

            self::tool('finish', 'إنهاء البلاغ', Heroicon::OutlinedCheckCircle, 'success', fn (ContentReport $r) => $r->isOpen(),
                [
                    Radio::make('founded')->label('النتيجة')->required()->options(['yes' => 'البلاغ صحيح', 'no' => 'البلاغ غير مؤسس'])
                        ->live()->afterStateUpdated(fn ($state, $set) => $set('message', $state === 'yes'
                            ? 'راجعنا بلاغك واتخذنا الإجراء اللازم. شكراً لأنك تساعدنا في حماية الجميع.'
                            : 'راجعنا بلاغك ولم نجد مخالفة لقواعد المنصة. إن تكرر الأمر، أبلغنا من جديد مع التفاصيل.')),
                    self::text('message', 'ما يقرؤه صاحب البلاغ'),
                    self::text('note', 'ملاحظة داخلية: ماذا فعلت ولماذا'),
                ],
                fn (ContentReport $r, array $data) => $service()->finish($r, static::staff(), $data['founded'] === 'yes', $data['note'], $data['message']),
                'انتهى البلاغ، وأُخبر صاحبه بالنتيجة.')
                ->modalDescription('هذه الخطوة تغلق البلاغ. استعمل الأدوات الأخرى أولاً إن كان هناك ما تفعله.'),

            self::tool('reopen', 'إعادة فتح البلاغ', Heroicon::OutlinedArrowUturnRight, 'warning', fn (ContentReport $r) => ! $r->isOpen(),
                [UserActions::reasonField()],
                fn (ContentReport $r, array $data) => $service()->reopen($r, static::staff(), $data['reason']), 'أُعيد فتح البلاغ.'),
        ];
    }

    private static function tool(string $name, string $label, Heroicon $icon, string $color, Closure $visible, array $fields, Closure $do, string $done): Action
    {
        return Action::make($name)->label($label)->icon($icon)->color($color)
            ->visible(fn (ContentReport $record) => static::allows('content.moderate') && $visible($record))
            ->schema($fields)
            ->action(function (ContentReport $record, array $data) use ($do, $done) {
                RunsAdminActions::run(fn () => $do($record, $data), $done);
                $record->refresh();
            });
    }

    private static function text(string $name, string $label, int $min = 5): Textarea
    {
        return Textarea::make($name)->label($label)->required()->minLength($min)->maxLength(1000)->rows(3);
    }

    /** @return array<int, string> */
    private static function findPeople(string $search): array
    {
        $like = '%' . mb_strtolower(trim($search)) . '%';
        $scope = app(StaffScopeService::class);

        return User::whereNotIn('role', ['admin', 'staff'])
            ->where(fn (Builder $q) => $q->whereRaw('lower(name) like ?', [$like])->orWhereRaw('lower(email) like ?', [$like])->orWhere('phone', 'like', $like))
            ->orderBy('name')->limit(30)->get()
            ->filter(fn (User $user) => $scope->allowsUser(static::staff(), $user))
            ->mapWithKeys(fn (User $user) => [$user->id => $user->name . ' · ' . (AdminFormat::ROLES[$user->role] ?? $user->role) . " · #{$user->id}"])->all();
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListContentReports::route('/'),
            'view' => Pages\ViewContentReport::route('/{record}'),
        ];
    }
}
