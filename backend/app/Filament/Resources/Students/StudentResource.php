<?php

namespace App\Filament\Resources\Students;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\CohortMember;
use App\Models\ParentStudent;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\StaffScopeService;
use App\Services\CacheManagerService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\TextInput;
use Filament\Infolists\Components\RepeatableEntry;
use Filament\Infolists\Components\TextEntry;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Students and parents: subscriptions, guardian links, extensions. */
class StudentResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'students.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = User::class;

    protected static ?string $slug = 'students';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedAcademicCap;

    protected static string | UnitEnum | null $navigationGroup = 'المستخدمون';

    protected static ?string $navigationLabel = 'التلاميذ والأولياء';

    protected static ?string $modelLabel = 'تلميذ / ولي';

    protected static ?string $pluralModelLabel = 'التلاميذ والأولياء';

    protected static ?int $navigationSort = 3;

    protected static bool $isGloballySearchable = false;

    public static function getEloquentQuery(): Builder
    {
        $query = parent::getEloquentQuery()->whereIn('role', ['student', 'parent'])
            ->withCount(['cohortMemberships as active_cohorts_count' => fn ($q) => $q->where('status', 'active')]);

        return app(StaffScopeService::class)->users($query, static::staff(), 'student');
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الاسم')->searchable()->sortable()->weight('bold')
                    ->description(fn (User $r) => $r->student_id ?: $r->email),
                TextColumn::make('role')->label('النوع')->badge()->formatStateUsing(fn ($state) => AdminFormat::ROLES[$state] ?? $state)
                    ->color(fn ($state) => $state === 'parent' ? 'warning' : 'gray'),
                TextColumn::make('academic_level')->label('المستوى')->limit(28)->placeholder('—'),
                TextColumn::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state)),
                TextColumn::make('active_cohorts_count')->label('أفواج نشطة')->sortable(),
                TextColumn::make('email')->label('البريد')->searchable()->toggleable(isToggledHiddenByDefault: true),
                TextColumn::make('phone')->label('الهاتف')->searchable()->toggleable(isToggledHiddenByDefault: true),
                TextColumn::make('created_at')->label('التسجيل')->date('Y-m-d')->sortable(),
            ])
            ->filters([
                SelectFilter::make('role')->label('النوع')->options(['student' => 'تلميذ', 'parent' => 'ولي أمر']),
                SelectFilter::make('wilaya')->label('الولاية')->options(AdminFormat::wilayaOptions())->searchable(),
            ])
            ->recordActions([
                ViewAction::make(),
                ActionGroup::make([self::extendAction(), self::linkParentAction(), ...UserActions::all()]),
            ]);
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الملف')->columns(3)->columnSpanFull()->schema([
                TextEntry::make('name')->label('الاسم')->weight('bold'),
                TextEntry::make('role')->label('النوع')->formatStateUsing(fn ($state) => AdminFormat::ROLES[$state] ?? $state)->badge(),
                TextEntry::make('student_id')->label('رقم التلميذ')->placeholder('—')->copyable(),
                TextEntry::make('email')->label('البريد'),
                TextEntry::make('phone')->label('الهاتف')->placeholder('—'),
                TextEntry::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state)),
                TextEntry::make('academic_level')->label('المستوى')->placeholder('—'),
                TextEntry::make('stream')->label('الشعبة')->placeholder('—'),
                TextEntry::make('guardian_link_code')->label('رمز ربط الولي')->placeholder('—'),
            ]),
            Section::make('الأفواج والاشتراكات')->columnSpanFull()->schema([
                RepeatableEntry::make('cohortMemberships')->hiddenLabel()
                    ->schema([
                        TextEntry::make('cohort.name')->label('الفوج'),
                        TextEntry::make('cohort.teacher.name')->label('الأستاذ')->placeholder('—'),
                        TextEntry::make('status')->label('الحالة')->badge(),
                        TextEntry::make('sessions_quota')->label('رصيد الحصص')->formatStateUsing(fn (CohortMember $record) => $record->hasUnlimitedSessions() ? 'دون حد' : $record->sessions_quota),
                        TextEntry::make('sessions_attended')->label('حصص محسوبة')->formatStateUsing(fn (CohortMember $record) => $record->usedLabel()),
                        TextEntry::make('ends_at')->label('ينتهي')->date('Y-m-d')->placeholder('—'),
                    ])
                    ->columns(6)
                    ->placeholder('لا توجد اشتراكات'),
            ]),
            Section::make('الأولياء / الأبناء')->columnSpanFull()->schema([
                RepeatableEntry::make('family')->hiddenLabel()
                    ->getStateUsing(fn (User $r) => ($r->role === 'parent' ? $r->children : $r->guardians)
                        ->map(fn (User $u) => ['name' => $u->name, 'email' => $u->email, 'relation' => $u->pivot?->relationship])->all())
                    ->schema([
                        TextEntry::make('name')->label('الاسم'),
                        TextEntry::make('email')->label('البريد'),
                        TextEntry::make('relation')->label('الصلة')->placeholder('—'),
                    ])
                    ->columns(3)
                    ->placeholder('لا يوجد ربط'),
            ]),
        ]);
    }

    public static function extendAction(): Action
    {
        return Action::make('extendSubscription')
            ->label('تمديد اشتراك / إضافة حصص')
            ->icon(Heroicon::OutlinedPlusCircle)
            ->color('success')
            ->visible(fn (User $record) => $record->role === 'student' && static::allows('students.manage'))
            ->schema([
                Select::make('member_id')->label('الفوج')->required()
                    ->options(fn (User $record) => CohortMember::with('cohort:id,name')->where('student_id', $record->id)->get()
                        ->mapWithKeys(fn (CohortMember $m) => [$m->id => ($m->cohort?->name ?? 'فوج') . ' — ' . $m->status])),
                TextInput::make('days')->label('أيام إضافية')->numeric()->minValue(0)->maxValue(90)->default(0),
                TextInput::make('sessions')->label('حصص إضافية')->numeric()->minValue(0)->maxValue(30)->default(0),
                UserActions::reasonField('السبب (تعويض، خطأ تقني...)'),
            ])
            ->action(function (User $record, array $data) {
                RunsAdminActions::run(function () use ($record, $data) {
                    $member = CohortMember::where('student_id', $record->id)->findOrFail($data['member_id']);
                    $days = (int) $data['days'];
                    $sessions = (int) $data['sessions'];
                    if ($days === 0 && $sessions === 0) {
                        throw new AdminActionException('حدد أياماً أو حصصاً إضافية.');
                    }
                    $before = $member->only(['ends_at', 'sessions_quota', 'status']);
                    $base = $member->ends_at && $member->ends_at->isFuture() ? $member->ends_at : now();
                    $openEnded = $member->status === 'active' && $member->ends_at === null;
                    $member->addSessions($sessions)->forceFill([
                        'ends_at' => $days > 0 && ! $openEnded ? $base->copy()->addDays($days) : $member->ends_at,
                        'status' => 'active',
                    ])->save();
                    app(CacheManagerService::class)->invalidateStudent($record->id);
                    app(AuditLogger::class)->log('student.subscription_extended', $record, $before, $member->only(['ends_at', 'sessions_quota', 'status']) + ['cohort_id' => $member->cohort_id], $data['reason'], 'students.manage');
                }, 'تم تمديد الاشتراك.');
            });
    }

    public static function linkParentAction(): Action
    {
        return Action::make('linkParent')
            ->label('ربط بولي أمر')
            ->icon(Heroicon::OutlinedUserGroup)
            ->color('gray')
            ->visible(fn (User $record) => $record->role === 'student' && static::allows('students.manage'))
            ->schema([
                TextInput::make('parent_email')->label('بريد حساب الولي')->email()->required(),
                Select::make('relationship')->label('الصلة')->options(['Father' => 'الأب', 'Mother' => 'الأم', 'Legal Guardian' => 'ولي شرعي'])->default('Legal Guardian'),
            ])
            ->action(function (User $record, array $data) {
                RunsAdminActions::run(function () use ($record, $data) {
                    $parent = User::where('email', $data['parent_email'])->where('role', 'parent')->first();
                    if (! $parent) {
                        throw new AdminActionException('لا يوجد حساب ولي أمر بهذا البريد.');
                    }
                    ParentStudent::updateOrCreate(
                        ['parent_id' => $parent->id, 'student_id' => $record->id],
                        ['relationship' => $data['relationship'] ?? 'Legal Guardian', 'status' => 'active', 'linked_at' => now()]
                    );
                    app(AuditLogger::class)->log('student.parent_linked', $record, after: ['parent_id' => $parent->id], permission: 'students.manage');
                }, 'تم ربط الولي بالتلميذ.');
            });
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListStudents::route('/'),
            'view' => Pages\ViewStudent::route('/{record}'),
        ];
    }
}
