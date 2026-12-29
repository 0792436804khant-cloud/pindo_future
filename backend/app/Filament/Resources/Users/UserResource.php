<?php

namespace App\Filament\Resources\Users;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\UserActions;
use App\Models\AdminAuditLog;
use App\Models\User;
use App\Services\Admin\StaffScopeService;
use BackedEnum;
use Filament\Actions\ActionGroup;
use Filament\Actions\ViewAction;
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
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Every account of the platform (students, teachers, parents) with the 360° profile. */
class UserResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'users.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = User::class;

    protected static ?string $slug = 'users';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedUsers;

    protected static string | UnitEnum | null $navigationGroup = 'المستخدمون';

    protected static ?string $navigationLabel = 'كل المستخدمين';

    protected static ?string $modelLabel = 'مستخدم';

    protected static ?string $pluralModelLabel = 'المستخدمون';

    protected static ?int $navigationSort = 1;

    protected static ?string $recordTitleAttribute = 'name';

    public static function getGloballySearchableAttributes(): array
    {
        return ['name', 'email', 'phone', 'student_id', 'teacher_id'];
    }

    public static function getEloquentQuery(): Builder
    {
        $query = parent::getEloquentQuery()->whereIn('role', ['student', 'teacher', 'parent']);
        $staff = static::staff();
        if ($staff && ! $staff->isSuperAdmin() && $staff->scopedWilayas() !== null) {
            $query->whereIn('wilaya', $staff->scopedWilayas());
        }

        return $query;
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('name')->label('الاسم')->searchable()->sortable()->weight('bold')
                    ->description(fn (User $r) => $r->email),
                TextColumn::make('role')->label('النوع')->badge()
                    ->formatStateUsing(fn (string $state) => AdminFormat::ROLES[$state] ?? $state)
                    ->color(fn (string $state) => match ($state) { 'teacher' => 'info', 'parent' => 'warning', default => 'gray' }),
                TextColumn::make('phone')->label('الهاتف')->searchable()->toggleable(),
                TextColumn::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state))->sortable(),
                TextColumn::make('academic_level')->label('المستوى')->limit(24)->toggleable(isToggledHiddenByDefault: true),
                IconColumn::make('suspended_at')->label('مجمّد')->boolean()
                    ->getStateUsing(fn (User $r) => $r->isSuspended())
                    ->trueColor('danger')->falseColor('gray')->trueIcon(Heroicon::OutlinedLockClosed)->falseIcon(Heroicon::OutlinedCheckCircle),
                TextColumn::make('last_active_at')->label('آخر نشاط')->since()->sortable()->placeholder('—'),
                TextColumn::make('created_at')->label('التسجيل')->date('Y-m-d')->sortable(),
            ])
            ->filters([
                SelectFilter::make('role')->label('النوع')->options(['student' => 'تلميذ', 'teacher' => 'أستاذ', 'parent' => 'ولي أمر']),
                SelectFilter::make('wilaya')->label('الولاية')->options(AdminFormat::wilayaOptions())->searchable(),
                TernaryFilter::make('suspended')->label('الحالة')
                    ->trueLabel('مجمّد')->falseLabel('نشط')
                    ->queries(
                        true: fn (Builder $query) => $query->whereNotNull('suspended_at'),
                        false: fn (Builder $query) => $query->whereNull('suspended_at'),
                    ),
            ])
            ->recordActions([
                ViewAction::make()->label('ملف 360°'),
                ActionGroup::make(UserActions::all()),
            ])
            ->searchPlaceholder('الاسم، البريد، الهاتف، رقم التلميذ...');
    }

    public static function infolist(Schema $schema): Schema
    {
        return $schema->components([
            Grid::make(3)->columnSpanFull()->schema([
                Section::make('الهوية')->columnSpan(1)->schema([
                    TextEntry::make('name')->label('الاسم')->weight('bold'),
                    TextEntry::make('role')->label('النوع')->badge()->formatStateUsing(fn ($state) => AdminFormat::ROLES[$state] ?? $state),
                    TextEntry::make('email')->label('البريد')->copyable(),
                    TextEntry::make('phone')->label('الهاتف')->placeholder('—')->copyable(),
                    TextEntry::make('wilaya')->label('الولاية')->formatStateUsing(fn ($state) => AdminFormat::wilaya($state)),
                    TextEntry::make('commune.name_ar')->label('البلدية')->placeholder('—'),
                    TextEntry::make('student_id')->label('رقم التلميذ')->placeholder('—')->visible(fn (User $r) => $r->role === 'student'),
                    TextEntry::make('teacher_id')->label('رقم الأستاذ')->placeholder('—')->visible(fn (User $r) => $r->role === 'teacher'),
                    TextEntry::make('academic_level')->label('المستوى')->placeholder('—')->visible(fn (User $r) => $r->role === 'student'),
                ]),
                Section::make('حالة الحساب')->columnSpan(1)->schema([
                    TextEntry::make('account_state')->label('الحالة')->badge()
                        ->getStateUsing(fn (User $r) => $r->isSuspended() ? 'مجمّد' : 'نشط')
                        ->color(fn (string $state) => $state === 'نشط' ? 'success' : 'danger'),
                    TextEntry::make('suspension_reason')->label('سبب التجميد')->placeholder('—')->visible(fn (User $r) => $r->isSuspended()),
                    TextEntry::make('verification_status')->label('التوثيق')->badge()
                        ->formatStateUsing(fn ($state) => AdminFormat::VERIFICATION[$state] ?? $state)
                        ->visible(fn (User $r) => $r->role === 'teacher'),
                    TextEntry::make('created_at')->label('تاريخ التسجيل')->dateTime('Y-m-d H:i'),
                    TextEntry::make('last_active_at')->label('آخر نشاط')->since()->placeholder('لم يُسجَّل بعد'),
                    TextEntry::make('devices')->label('الأجهزة المسجلة للإشعارات')
                        ->getStateUsing(fn (User $r) => \App\Models\DeviceToken::where('user_id', $r->id)->count()
                            + \App\Models\WebPushSubscription::where('user_id', $r->id)->count()),
                ]),
                Section::make('الاشتراكات والمال')->columnSpan(1)->schema([
                    TextEntry::make('active_cohorts')->label('أفواج نشطة')
                        ->getStateUsing(fn (User $r) => $r->cohortMemberships()->where('status', 'active')->count()),
                    TextEntry::make('orders_total')->label('مجموع المدفوعات المؤكدة')
                        ->getStateUsing(fn (User $r) => AdminFormat::dzd(\App\Models\Order::where('user_id', $r->id)->where('status', 'completed')->sum('amount'))),
                    TextEntry::make('pending_orders')->label('وصولات قيد المراجعة')
                        ->getStateUsing(fn (User $r) => \App\Models\Order::where('user_id', $r->id)->where('status', 'pending')->count()),
                    TextEntry::make('teacher_cohorts')->label('أفواج الأستاذ')
                        ->visible(fn (User $r) => $r->role === 'teacher')
                        ->getStateUsing(fn (User $r) => $r->cohorts()->count()),
                    TextEntry::make('reports_against')->label('بلاغات ضده')
                        ->getStateUsing(fn (User $r) => \App\Models\ContentReport::where('reported_user_id', $r->id)->count()),
                ]),
            ]),
            Section::make('آخر الطلبات والوصولات')->collapsible()->columnSpanFull()->schema([
                RepeatableEntry::make('recent_orders')->hiddenLabel()
                    ->getStateUsing(fn (User $r) => \App\Models\Order::where('user_id', $r->id)->latest()->limit(8)->get()
                        ->map(fn ($o) => [
                            'order' => $o->order_number,
                            'amount' => AdminFormat::dzd($o->amount),
                            'status' => $o->status,
                            'date' => $o->created_at?->format('Y-m-d'),
                        ])->all())
                    ->columns(4)
                    ->schema([
                        TextEntry::make('order')->label('الطلب'),
                        TextEntry::make('amount')->label('المبلغ'),
                        TextEntry::make('status')->label('الحالة')->badge(),
                        TextEntry::make('date')->label('التاريخ'),
                    ])
                    ->placeholder('لا توجد طلبات'),
            ]),
            Section::make('ملاحظات داخلية')->collapsible()->columnSpanFull()
                ->visible(fn () => static::allows('users.notes', 'users.view'))
                ->schema([
                    RepeatableEntry::make('adminNotes')->hiddenLabel()
                        ->schema([
                            TextEntry::make('body')->hiddenLabel()->columnSpan(3),
                            TextEntry::make('author.name')->label('بواسطة')->placeholder('—'),
                            TextEntry::make('created_at')->label('التاريخ')->since(),
                        ])
                        ->columns(5)
                        ->placeholder('لا توجد ملاحظات'),
                ]),
            Section::make('سجل الإجراءات الإدارية على هذا الحساب')->collapsible()->collapsed()->columnSpanFull()
                ->visible(fn () => static::allows('audit.view'))
                ->schema([
                    RepeatableEntry::make('audit')->hiddenLabel()
                        ->getStateUsing(fn (User $r) => AdminAuditLog::where('subject_type', 'User')->where('subject_id', $r->id)
                            ->latest('id')->limit(15)->get()
                            ->map(fn (AdminAuditLog $l) => [
                                'action' => $l->action,
                                'actor' => $l->actor_name ?? 'النظام',
                                'reason' => $l->reason,
                                'at' => $l->created_at?->format('Y-m-d H:i'),
                            ])->all())
                        ->columns(4)
                        ->schema([
                            TextEntry::make('action')->label('الإجراء')->badge(),
                            TextEntry::make('actor')->label('بواسطة'),
                            TextEntry::make('reason')->label('السبب')->placeholder('—'),
                            TextEntry::make('at')->label('التاريخ'),
                        ])
                        ->placeholder('لا شيء'),
                ]),
        ]);
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListUsers::route('/'),
            'view' => Pages\ViewUser::route('/{record}'),
        ];
    }

    public static function scopes(): StaffScopeService
    {
        return app(StaffScopeService::class);
    }
}
