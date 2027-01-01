<?php

namespace App\Filament\Resources\Teachers;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\Commune;
use App\Models\TeacherVerification;
use App\Models\TeacherVisit;
use App\Models\User;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\StaffScopeService;
use App\Services\Admin\TeacherPerformanceService;
use App\Services\Admin\TeacherReviewService;
use App\Services\Teachers\TeacherVerificationService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\DatePicker;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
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

/** Teachers: verification queue (KYC), performance card, field visits, place on the map. */
class TeacherResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'teachers.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = User::class;

    protected static ?string $slug = 'teachers';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedIdentification;

    protected static string | UnitEnum | null $navigationGroup = 'المستخدمون';

    protected static ?string $navigationLabel = 'الأساتذة';

    protected static ?string $modelLabel = 'أستاذ';

    protected static ?string $pluralModelLabel = 'الأساتذة';

    protected static ?int $navigationSort = 2;

    protected static ?string $recordTitleAttribute = 'name';

    protected static bool $isGloballySearchable = false;

    public static function getNavigationBadge(): ?string
    {
        $count = static::getEloquentQuery()->where('verification_status', 'pending')->count();

        return $count > 0 ? (string) $count : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'warning';
    }

    public static function getEloquentQuery(): Builder
    {
        return app(StaffScopeService::class)->users(
            parent::getEloquentQuery()->where('role', 'teacher')->with('verificationFile'),
            static::staff(),
            'teacher'
        );
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الأستاذ')->searchable()->sortable()->weight('bold')
                    ->description(fn (User $r) => $r->email),
                TextColumn::make('teaching_subjects')->label('المواد')->badge()->limitList(2)->separator(','),
                TextColumn::make('teaching_levels')->label('المستويات')->badge()->color('gray')->limitList(2)->toggleable(),
                TextColumn::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state))->sortable(),
                TextColumn::make('commune.name_ar')->label('البلدية')->placeholder('—')->toggleable(),
                TextColumn::make('verification_status')->label('التوثيق')->badge()
                    ->formatStateUsing(fn ($state) => AdminFormat::VERIFICATION[$state] ?? ($state ?: 'غير موثّق'))
                    ->color(fn ($state) => match ($state) { 'verified' => 'success', 'pending' => 'warning', 'rejected' => 'danger', default => 'gray' }),
                IconColumn::make('has_id')->label('البطاقة')->boolean()->tooltip('أرسل صورة بطاقة هويته')
                    ->getStateUsing(fn (User $r) => filled($r->verificationFile?->id_document_path))->trueColor('success')->falseColor('gray'),
                IconColumn::make('suspended')->label('معلّق')->boolean()->getStateUsing(fn (User $r) => $r->isSuspended())
                    ->trueColor('danger')->falseColor('gray'),
                TextColumn::make('created_at')->label('التسجيل')->since()->sortable(),
            ])
            ->filters([
                SelectFilter::make('verification_status')->label('التوثيق')->options(AdminFormat::VERIFICATION),
                SelectFilter::make('wilaya')->label('الولاية')->options(AdminFormat::wilayaOptions())->searchable(),
            ])
            ->recordActions([
                ViewAction::make()->label('البطاقة'),
                ActionGroup::make([
                    self::approveAction(),
                    self::rejectAction(),
                    ...UserActions::all('teachers.suspend'),
                ]),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(3)->columnSpanFull()->schema([
                Section::make('الملف')->columnSpan(1)->schema([
                    TextEntry::make('name')->label('الاسم')->weight('bold'),
                    TextEntry::make('teacher_id')->label('رقم الأستاذ')->placeholder('—')->copyable(),
                    TextEntry::make('email')->label('البريد')->copyable(),
                    TextEntry::make('phone')->label('الهاتف')->placeholder('—'),
                    TextEntry::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state)),
                    TextEntry::make('commune.name_ar')->label('البلدية')->placeholder('غير محددة'),
                    TextEntry::make('teaching_subjects')->label('المواد')->badge(),
                    TextEntry::make('teaching_levels')->label('المستويات')->badge()->color('gray'),
                ]),
                Section::make('التوثيق')->columnSpan(1)->schema([
                    TextEntry::make('verification_status')->label('الحالة')->badge()
                        ->formatStateUsing(fn ($state) => AdminFormat::VERIFICATION[$state] ?? ($state ?: 'غير موثّق'))
                        ->color(fn ($state) => match ($state) { 'verified' => 'success', 'pending' => 'warning', 'rejected' => 'danger', default => 'gray' }),
                    TextEntry::make('verification_phone')->label('الهاتف (ضروري)')->placeholder('لم يكتبه')->copyable()->getStateUsing(fn (User $r) => $r->phone),
                    self::documentEntry(TeacherVerificationService::SLOT_ID, 'بطاقة الهوية (ضرورية)', 'لم يرسلها',
                        fn (User $r) => TeacherVerification::ID_TYPES[$r->verificationFile?->id_document_type] ?? null),
                    TextEntry::make('kind')->label('يعرّف نفسه')->placeholder('لم يختر')->getStateUsing(fn (User $r) => $r->verificationFile?->kindLabel()),
                    self::documentEntry(TeacherVerificationService::SLOT_PROOF, 'شهادة أو وثيقة (اختيارية)', 'لا توجد',
                        fn (User $r) => TeacherVerification::PROOF_TYPES[$r->verificationFile?->proof_type] ?? null),
                    TextEntry::make('verificationFile.submitted_at')->label('أرسل الملف')->since()->placeholder('—'),
                    // Sent by older versions of the app.
                    TextEntry::make('national_id_or_diploma')->label('رقم الهوية / الشهادة')->visible(fn (User $r) => filled($r->national_id_or_diploma)),
                    TextEntry::make('rejection_reason')->label('سبب الرفض')->placeholder('—'),
                    TextEntry::make('verified_at')->label('تاريخ التوثيق')->dateTime('Y-m-d')->placeholder('—'),
                ]),
                Section::make('بطاقة الأداء (30 يوماً)')->columnSpan(1)->schema(self::performanceEntries()),
            ]),
            Section::make('الزيارات الميدانية')->collapsible()->columnSpanFull()->schema([
                RepeatableEntry::make('visits')->hiddenLabel()
                    ->getStateUsing(fn (User $r) => TeacherVisit::where('teacher_id', $r->id)->with('staff:id,name')->latest('visited_on')->limit(20)->get()
                        ->map(fn (TeacherVisit $v) => [
                            'date' => $v->visited_on?->format('Y-m-d'),
                            'purpose' => TeacherVisit::PURPOSES[$v->purpose] ?? $v->purpose,
                            'outcome' => $v->outcome,
                            'staff' => $v->staff?->name,
                        ])->all())
                    ->columns(4)
                    ->schema([
                        TextEntry::make('date')->label('التاريخ'),
                        TextEntry::make('purpose')->label('الغرض')->badge(),
                        TextEntry::make('outcome')->label('النتيجة')->placeholder('—'),
                        TextEntry::make('staff')->label('بواسطة')->placeholder('—'),
                    ])
                    ->placeholder('لا توجد زيارات مسجلة'),
            ]),
        ]);
    }

    /** The type of the document, as a link that works for half an hour. */
    private static function documentEntry(string $slot, string $label, string $missing, callable $type): TextEntry
    {
        $url = fn (User $r) => app(TeacherVerificationService::class)->documentUrl($r, $slot);

        return TextEntry::make("document_{$slot}")->label($label)->placeholder($missing)->color('primary')
            ->icon(fn ($state) => $state ? Heroicon::OutlinedArrowTopRightOnSquare : null)
            ->getStateUsing(fn (User $r) => $url($r) === null ? null : 'فتح: ' . ($type($r) ?? 'الوثيقة'))
            ->url($url, shouldOpenInNewTab: true);
    }

    /** @return list<TextEntry> */
    private static function performanceEntries(): array
    {
        $card = function (User $r): array {
            static $cache = [];

            return $cache[$r->id] ??= app(TeacherPerformanceService::class)->card($r);
        };
        $entry = fn (string $key, string $label, ?callable $format = null) => TextEntry::make("perf_{$key}")->label($label)
            ->getStateUsing(function (User $r) use ($card, $key, $format) {
                $value = $card($r)[$key] ?? null;

                return $format ? $format($value) : ($value ?? '—');
            });

        return [
            $entry('cohorts', 'الأفواج'),
            $entry('active_students', 'التلاميذ النشطون'),
            $entry('sessions_held', 'الحصص المنجزة'),
            $entry('hours_taught', 'ساعات التدريس'),
            $entry('attendance_rate', 'متوسط الحضور', fn ($v) => $v === null ? '—' : "{$v}%"),
            $entry('sessions_cancelled', 'حصص ملغاة'),
            $entry('sessions_missed', 'حصص غاب عنها الأستاذ'),
            $entry('late_or_missed_alerts', 'تأخر / انقطاع'),
            $entry('reports', 'بلاغات ضده'),
            $entry('earned_period', 'أرباح الفترة', fn ($v) => AdminFormat::dzd($v)),
            $entry('earned_net', 'مجموع الأرباح', fn ($v) => AdminFormat::dzd($v)),
        ];
    }

    public static function approveAction(): Action
    {
        return Action::make('approveTeacher')
            ->label('قبول التوثيق')
            ->icon(Heroicon::OutlinedCheckCircle)
            ->color('success')
            ->visible(fn (User $record) => $record->verification_status !== 'verified' && static::allows('teachers.approve'))
            ->requiresConfirmation()
            ->modalDescription(function (User $record) {
                $missing = array_filter([blank($record->phone) ? 'رقم الهاتف' : null, blank($record->verificationFile?->id_document_path) ? 'صورة بطاقة الهوية' : null]);

                return $missing === []
                    ? 'تأكد أن البطاقة واضحة وأن الاسم يطابق الحساب. تظهر بعدها شارة التوثيق للتلاميذ.'
                    : 'انتبه: لم يرسل ' . implode(' ولا ', $missing) . '. هل توثّقه رغم ذلك؟';
            })
            ->action(fn (User $record) => RunsAdminActions::run(
                fn () => app(TeacherReviewService::class)->approve($record, static::staff()),
                'تم توثيق الأستاذ.'
            ));
    }

    public static function rejectAction(): Action
    {
        return Action::make('rejectTeacher')
            ->label('رفض التوثيق')
            ->icon(Heroicon::OutlinedXCircle)
            ->color('danger')
            ->visible(fn (User $record) => $record->verification_status !== 'rejected' && static::allows('teachers.approve'))
            ->schema([
                Select::make('preset')->label('سبب جاهز')->options([
                    'صورة البطاقة غير واضحة أو مقطوعة.' => 'الصورة غير واضحة',
                    'الاسم في البطاقة لا يطابق اسم الحساب.' => 'الاسم غير مطابق',
                    'رقم الهاتف خاطئ أو لا يرد.' => 'الهاتف خاطئ',
                    'الصورة المرسلة ليست بطاقة هوية.' => 'ليست بطاقة هوية',
                    'الوثيقة منتهية الصلاحية.' => 'وثيقة منتهية',
                ])->live()->afterStateUpdated(fn ($state, $set) => $set('reason', $state)),
                UserActions::reasonField('السبب الذي سيصل للأستاذ'),
            ])
            ->action(fn (User $record, array $data) => RunsAdminActions::run(
                fn () => app(TeacherReviewService::class)->reject($record, $data['reason'], static::staff()),
                'تم رفض الملف وإشعار الأستاذ.'
            ));
    }

    public static function recordVisitAction(): Action
    {
        return Action::make('recordVisit')
            ->label('تسجيل زيارة')
            ->icon(Heroicon::OutlinedMapPin)
            ->color('gray')
            ->visible(fn () => static::allows('teachers.visits'))
            ->schema([
                DatePicker::make('visited_on')->label('تاريخ الزيارة')->required()->default(now())->maxDate(now()),
                Select::make('purpose')->label('الغرض')->options(TeacherVisit::PURPOSES)->required(),
                Textarea::make('outcome')->label('النتيجة / الملاحظات')->maxLength(1000),
            ])
            ->action(function (User $record, array $data) {
                RunsAdminActions::run(function () use ($record, $data) {
                    $visit = TeacherVisit::create($data + ['teacher_id' => $record->id, 'staff_id' => static::staff()->id]);
                    app(AuditLogger::class)->log('teacher.visit_recorded', $record, after: $visit->only(['visited_on', 'purpose']), permission: 'teachers.visits');
                }, 'تم تسجيل الزيارة.');
            });
    }

    public static function setCommuneAction(): Action
    {
        return Action::make('setCommune')
            ->label('تحديد البلدية')
            ->icon(Heroicon::OutlinedMapPin)
            ->color('gray')
            ->visible(fn () => static::allows('teachers.approve', 'teachers.visits'))
            ->fillForm(fn (User $record) => ['wilaya' => $record->wilaya, 'commune_id' => $record->commune_id])
            ->schema([
                Select::make('wilaya')->label('الولاية')->options(AdminFormat::wilayaOptions())->required()->live()->searchable(),
                Select::make('commune_id')->label('البلدية')->required()->searchable()
                    ->options(fn ($get) => Commune::where('wilaya_code', (int) $get('wilaya'))->orderBy('name_ar')->pluck('name_ar', 'id')),
            ])
            ->action(function (User $record, array $data) {
                RunsAdminActions::run(function () use ($record, $data) {
                    $before = $record->only(['wilaya', 'commune_id']);
                    $record->forceFill(['wilaya' => (int) $data['wilaya'], 'commune_id' => (int) $data['commune_id']])->save();
                    app(AuditLogger::class)->log('teacher.location_updated', $record, $before, $record->only(['wilaya', 'commune_id']), permission: 'teachers.approve');
                }, 'تم تحديث موقع الأستاذ على الخريطة.');
            });
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListTeachers::route('/'),
            'view' => Pages\ViewTeacher::route('/{record}'),
        ];
    }
}
