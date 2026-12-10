<?php

namespace App\Filament\Resources\ContentReports;

use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Models\ClassroomMessage;
use App\Models\ContentReport;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\UserAdminService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** User reports (chat messages, behaviour in class): resolve, remove the message, suspend. */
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

    public const STATUSES = ['pending' => 'جديد', 'resolved' => 'تمت المعالجة', 'dismissed' => 'مرفوض'];

    public static function getNavigationBadge(): ?string
    {
        $n = ContentReport::where('status', 'pending')->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return 'danger';
    }

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['reporter:id,name', 'reportedUser:id,name,role,suspended_at', 'classroomMessage', 'classroomSession:id,title']);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('reason')->label('السبب')->badge()->color('danger'),
                TextColumn::make('reportedUser.name')->label('المُبلَّغ عنه')->placeholder('—')->searchable(),
                TextColumn::make('reporter.name')->label('المُبلِّغ')->placeholder('—'),
                TextColumn::make('classroomMessage.message')->label('الرسالة')->limit(60)->placeholder('—')->wrap(),
                TextColumn::make('details')->label('التفاصيل')->limit(60)->placeholder('—')->toggleable(),
                TextColumn::make('classroomSession.title')->label('الحصة')->limit(25)->placeholder('—')->toggleable(),
                TextColumn::make('status')->label('الحالة')->badge()->formatStateUsing(fn ($state) => self::STATUSES[$state] ?? $state)
                    ->color(fn ($state) => match ($state) { 'pending' => 'warning', 'resolved' => 'success', default => 'gray' }),
                TextColumn::make('created_at')->label('منذ')->since()->sortable(),
            ])
            ->filters([SelectFilter::make('status')->label('الحالة')->options(self::STATUSES)->default('pending')])
            ->recordActions([self::resolveAction()]);
    }

    public static function resolveAction(): Action
    {
        return Action::make('resolve')
            ->label('معالجة')
            ->icon(Heroicon::OutlinedCheckCircle)
            ->color('primary')
            ->visible(fn (ContentReport $record) => $record->status === 'pending' && static::allows('content.moderate'))
            ->schema([
                Select::make('decision')->label('القرار')->required()->options([
                    'resolved' => 'البلاغ صحيح (تمت المعالجة)',
                    'dismissed' => 'البلاغ غير مؤسس (رفض)',
                ])->default('resolved'),
                Toggle::make('delete_message')->label('حذف الرسالة المبلغ عنها')
                    ->visible(fn (ContentReport $record) => $record->classroom_message_id !== null),
                Toggle::make('suspend_user')->label('تجميد حساب المُبلَّغ عنه')
                    ->visible(fn (ContentReport $record) => $record->reportedUser !== null && ! $record->reportedUser->isSuspended() && static::allows('users.suspend')),
                Textarea::make('note')->label('ملاحظة المعالجة (تُحفظ في سجل التدقيق)')->required()->minLength(5)->maxLength(1000),
            ])
            ->action(function (ContentReport $record, array $data) {
                RunsAdminActions::run(function () use ($record, $data) {
                    $actor = static::staff();
                    if (! empty($data['delete_message']) && $record->classroom_message_id) {
                        ClassroomMessage::whereKey($record->classroom_message_id)->delete();
                    }
                    if (! empty($data['suspend_user']) && $record->reportedUser) {
                        app(UserAdminService::class)->suspend($record->reportedUser, 'بلاغ #' . $record->id . ': ' . $data['note'], $actor);
                    }
                    $record->forceFill([
                        'status' => $data['decision'],
                        'resolved_by' => $actor->id,
                        'resolved_at' => now(),
                        'resolution_note' => $data['note'],
                    ])->save();
                    app(AuditLogger::class)->log('report.' . $data['decision'], $record, ['status' => 'pending'], [
                        'status' => $data['decision'],
                        'message_deleted' => (bool) ($data['delete_message'] ?? false),
                        'user_suspended' => (bool) ($data['suspend_user'] ?? false),
                    ], $data['note'], 'content.moderate');
                }, 'تمت معالجة البلاغ.');
            });
    }

    public static function getPages(): array
    {
        return ['index' => Pages\ListContentReports::route('/')];
    }
}
