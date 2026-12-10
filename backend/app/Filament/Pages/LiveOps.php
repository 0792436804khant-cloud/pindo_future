<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\AdminGate;
use App\Filament\Concerns\RunsAdminActions;
use App\Filament\Concerns\UserActions;
use App\Filament\Widgets\OpenLiveAlerts;
use App\Models\ClassroomSession;
use App\Models\LiveAlert;
use App\Services\Admin\LiveOpsService;
use App\Services\Admin\StaffScopeService;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Actions\ActionGroup;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Pages\Page;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Concerns\InteractsWithTable;
use Filament\Tables\Contracts\HasTable;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Every class that is live now or about to start, with the controls of the operations room. */
class LiveOps extends Page implements HasTable
{
    use InteractsWithTable;

    protected string $view = 'filament.pages.live-ops';

    protected static ?string $slug = 'live-ops';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedSignal;

    protected static string | UnitEnum | null $navigationGroup = 'العمليات';

    protected static ?string $navigationLabel = 'مركز البث المباشر';

    protected static ?string $title = 'مركز البث المباشر';

    protected static ?int $navigationSort = 1;

    public static function canAccess(): bool
    {
        return AdminGate::allows('live.view');
    }

    public static function getNavigationBadge(): ?string
    {
        $n = ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)->count();

        return $n > 0 ? (string) $n : null;
    }

    public static function getNavigationBadgeColor(): ?string
    {
        return LiveAlert::open()->exists() ? 'danger' : 'success';
    }

    protected function getHeaderWidgets(): array
    {
        return [OpenLiveAlerts::class];
    }

    public function getHeaderWidgetsColumns(): int | array
    {
        return 1;
    }

    public function table(Table $table): Table
    {
        $query = ClassroomSession::query()
            ->with(['teacher:id,name,wilaya', 'cohort:id,name'])
            ->withCount(['attendances as attended_count' => fn (Builder $q) => $q->where('role', 'student')])
            ->where(fn (Builder $q) => $q
                ->where('status', ClassroomSession::STATUS_ACTIVE)
                ->orWhere(fn (Builder $q) => $q->where('status', ClassroomSession::STATUS_SCHEDULED)
                    ->whereBetween('scheduled_at', [now()->subHours(3), now()->addHours(2)])));

        return $table
            ->query(app(StaffScopeService::class)->sessions($query, AdminGate::user()))
            ->poll('5s')
            ->defaultSort('scheduled_at')
            ->heading('الحصص المباشرة والقادمة (ساعتان)')
            ->columns([
                TextColumn::make('title')->label('الحصة')->weight('bold')->searchable()
                    ->description(fn (ClassroomSession $r) => $r->cohort?->name),
                TextColumn::make('teacher.name')->label('الأستاذ')->searchable()
                    ->description(fn (ClassroomSession $r) => AdminFormat::wilaya($r->teacher?->wilaya)),
                TextColumn::make('status')->label('الحالة')->badge()
                    ->formatStateUsing(fn ($state, ClassroomSession $r) => match ($state) {
                        'active' => 'مباشر',
                        'scheduled' => $r->scheduled_at?->isPast() ? 'متأخرة' : 'مجدولة',
                        default => $state,
                    })
                    ->color(fn ($state, ClassroomSession $r) => match (true) {
                        $state === 'active' => 'success',
                        $r->scheduled_at?->isPast() => 'danger',
                        default => 'gray',
                    }),
                TextColumn::make('scheduled_at')->label('الموعد')->dateTime('H:i')
                    ->description(fn (ClassroomSession $r) => $r->started_at ? 'بدأت ' . $r->started_at->diffForHumans() : null),
                TextColumn::make('live_participants_count')->label('متصلون الآن')
                    ->formatStateUsing(fn ($state, ClassroomSession $r) => $state . ' (الذروة ' . $r->peak_participants_count . ')'),
                TextColumn::make('attended_count')->label('حضروا'),
                TextColumn::make('teacher_link')->label('الأستاذ')
                    ->getStateUsing(fn (ClassroomSession $r) => match (true) {
                        $r->teacher_disconnected_at !== null && $r->status === 'active' => 'منقطع',
                        $r->teacher_connected_at !== null => 'متصل',
                        default => '—',
                    })
                    ->badge()->color(fn ($state) => match ($state) { 'متصل' => 'success', 'منقطع' => 'danger', default => 'gray' }),
                TextColumn::make('recording_status')->label('التسجيل')->badge()->placeholder('—')
                    ->formatStateUsing(fn ($state) => ['recording' => 'جارٍ', 'saved' => 'محفوظ', 'failed' => 'فشل'][$state] ?? $state)
                    ->color(fn ($state) => match ($state) { 'recording' => 'info', 'saved' => 'success', 'failed' => 'danger', default => 'gray' }),
            ])
            ->filters([
                SelectFilter::make('status')->label('الحالة')->options(['active' => 'مباشر', 'scheduled' => 'مجدولة']),
            ])
            ->recordActions([
                Action::make('monitor')->label('مراقبة')->icon(Heroicon::OutlinedTv)->color('info')->button()
                    ->visible(fn (ClassroomSession $r) => $r->status === 'active' && AdminGate::allows('live.monitor'))
                    ->url(fn (ClassroomSession $r) => LiveMonitor::getUrl(['session' => $r->id]), shouldOpenInNewTab: true),
                ActionGroup::make([
                    $this->messageAction(),
                    $this->participantAction('kick'),
                    $this->participantAction('mute'),
                    $this->terminateAction(),
                ]),
            ])
            ->emptyStateHeading('لا توجد حصص مباشرة الآن')
            ->emptyStateIcon(Heroicon::OutlinedSignal);
    }

    private function messageAction(): Action
    {
        return Action::make('message')->label('رسالة للحصة')->icon(Heroicon::OutlinedChatBubbleLeftRight)
            ->visible(fn (ClassroomSession $r) => $r->status === 'active' && AdminGate::allows('live.kick'))
            ->schema([Textarea::make('text')->label('الرسالة (تظهر لكل الحاضرين كإشعار من الإدارة)')->required()->maxLength(300)])
            ->action(fn (ClassroomSession $record, array $data) => RunsAdminActions::run(
                fn () => app(LiveOpsService::class)->sendMessage($record, $data['text'], AdminGate::user()),
                'أُرسلت الرسالة.'
            ));
    }

    private function participantAction(string $kind): Action
    {
        $kick = $kind === 'kick';

        return Action::make($kind)
            ->label($kick ? 'طرد مشارك' : 'كتم مشارك')
            ->icon($kick ? Heroicon::OutlinedArrowRightStartOnRectangle : Heroicon::OutlinedSpeakerXMark)
            ->color($kick ? 'danger' : 'warning')
            ->visible(fn (ClassroomSession $r) => $r->status === 'active' && AdminGate::allows('live.kick'))
            ->schema(fn (ClassroomSession $record) => array_values(array_filter([
                Select::make('identity')->label('المشارك')->required()->searchable()
                    ->options(collect(app(LiveOpsService::class)->participants($record))
                        ->mapWithKeys(fn ($p) => [$p['identity'] => ($p['name'] ?: $p['identity']) . ($p['role'] === 'teacher' ? ' (الأستاذ)' : '')])
                        ->all())
                    ->helperText('القائمة من خادم البث مباشرة.'),
                $kick ? UserActions::reasonField() : null,
            ])))
            ->action(function (ClassroomSession $record, array $data) use ($kick) {
                $service = app(LiveOpsService::class);
                RunsAdminActions::run(
                    fn () => $kick
                        ? $service->removeParticipant($record, $data['identity'], $data['reason'], AdminGate::user())
                        : $service->muteParticipant($record, $data['identity'], AdminGate::user()),
                    $kick ? 'تم إخراج المشارك.' : 'تم كتم الميكروفون.'
                );
            });
    }

    private function terminateAction(): Action
    {
        return Action::make('terminate')->label('إنهاء الحصة')->icon(Heroicon::OutlinedStopCircle)->color('danger')
            ->visible(fn (ClassroomSession $r) => $r->status === 'active' && AdminGate::allows('live.terminate'))
            ->modalHeading('إنهاء الحصة فوراً')
            ->modalDescription('ستُغلق الغرفة ويخرج كل المشاركين. يُسجَّل السبب في سجل التدقيق.')
            ->schema([UserActions::reasonField()])
            ->action(fn (ClassroomSession $record, array $data) => RunsAdminActions::run(
                fn () => app(LiveOpsService::class)->terminate($record, $data['reason'], AdminGate::user()),
                'تم إنهاء الحصة.'
            ));
    }
}
