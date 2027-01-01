<?php

namespace App\Filament\Resources\Subscriptions;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Filament\Resources\Receipts\ReceiptResource;
use App\Models\CohortMember;
use App\Models\Order;
use App\Models\StudyCohort;
use App\Models\User;
use App\Support\CohortNumber;
use BackedEnum;
use Filament\Actions\Action;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Grouping\Group;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/**
 * Who has what in every cohort. Students of one cohort do not all have the same subscription:
 * full bundle, live only, library only, ended, or still waiting for their receipt.
 */
class SubscriptionResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'receipts.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = CohortMember::class;

    protected static ?string $slug = 'subscriptions';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedUserGroup;

    protected static string | UnitEnum | null $navigationGroup = 'المالية';

    protected static ?string $navigationLabel = 'اشتراكات الأفواج';

    protected static ?string $modelLabel = 'اشتراك';

    protected static ?string $pluralModelLabel = 'اشتراكات الأفواج';

    protected static ?int $navigationSort = 2;

    protected static bool $isGloballySearchable = false;

    private const STATES = [
        'both' => 'الحصص والمكتبة',
        'live' => 'الحصص فقط (بدون مكتبة)',
        'library' => 'المكتبة فقط (بدون حصص)',
        'waiting' => 'ينتظر قبول الوصل',
        'ended' => 'انتهى اشتراكه',
        'cancelled' => 'ملغى',
    ];

    private const COLORS = ['both' => 'primary', 'live' => 'info', 'library' => 'success', 'waiting' => 'warning', 'ended' => 'danger', 'cancelled' => 'gray'];

    /** What the student has now, which can differ from what the last receipt bought. */
    private static function state(CohortMember $member): string
    {
        return match (true) {
            $member->status === 'pending' => 'waiting',
            $member->hasEnded() => 'ended',
            $member->status !== 'active' => 'cancelled',
            ! $member->hasLibraryNow() => 'live',
            ! $member->live_access => 'library',
            default => 'both',
        };
    }

    public static function stateLabel(CohortMember $member): string
    {
        return match (self::state($member)) {
            'waiting' => 'ينتظر قبول الوصل',
            'ended' => "انتهى في {$member->ends_at->format('Y-m-d')}",
            'cancelled' => 'ملغى',
            default => $member->ends_at ? "سارٍ حتى {$member->ends_at->format('Y-m-d')}" : 'سارٍ',
        };
    }

    public static function accessLabel(CohortMember $member): string
    {
        return self::STATES[self::state($member)];
    }

    public static function getEloquentQuery(): Builder
    {
        $paid = fn (string $select) => Order::selectRaw($select)
            ->whereColumn('orders.user_id', 'cohort_members.student_id')->whereColumn('orders.cohort_id', 'cohort_members.cohort_id')
            ->where('status', Order::STATUS_COMPLETED);

        return parent::getEloquentQuery()
            ->with(['student:id,name,student_id,phone', 'cohort:id,name,teacher_id,institution_id', 'cohort.teacher:id,name,teacher_id', 'cohort.institution:id,name'])
            ->addSelect([
                'paid_total' => $paid('coalesce(sum(coalesce(verified_amount, paid_amount, amount) - refunded_amount), 0)'),
                'last_receipt_id' => Order::selectRaw('max(id)')
                    ->whereColumn('orders.user_id', 'cohort_members.student_id')->whereColumn('orders.cohort_id', 'cohort_members.cohort_id')
                    ->whereNotNull('receipt_image_path'),
            ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->groups([self::cohortGroup()])
            ->defaultGroup('cohort')
            ->groupingSettingsHidden()
            ->paginated([25, 50, 100])
            ->columns([
                TextColumn::make('student.name')->label('التلميذ')->searchable()->weight('bold')
                    ->description(fn (CohortMember $r) => collect([$r->student?->student_id, $r->student?->phone])->filter()->implode(' · ') ?: null),
                TextColumn::make('access')->label('ما يُفتح له الآن')->badge()
                    ->getStateUsing(fn (CohortMember $r) => self::accessLabel($r))
                    ->color(fn (CohortMember $r) => self::COLORS[self::state($r)]),
                TextColumn::make('package_type')->label('آخر باقة اشتراها')->placeholder('—')
                    ->formatStateUsing(fn (?string $state) => Order::PRODUCT_LABELS[$state] ?? $state)
                    ->description(fn (CohortMember $r) => $r->price_paid_dzd > 0 ? 'بسعر ' . AdminFormat::dzd($r->price_paid_dzd) : 'مجاناً'),
                TextColumn::make('paid_total')->label('مجموع ما دفعه')
                    ->formatStateUsing(fn ($state) => AdminFormat::dzd($state))
                    ->color(fn ($state) => (float) $state > 0 ? 'success' : 'gray'),
                TextColumn::make('sessions')->label('الحصص الباقية')
                    ->getStateUsing(fn (CohortMember $r) => $r->live_access ? "{$r->remainingSessions()} من {$r->sessions_quota}" : null)->placeholder('—')
                    ->description(fn (CohortMember $r) => $r->sessions_absent > 0 ? "غاب عن {$r->sessions_absent}" : null),
                TextColumn::make('ends_at')->label('الاشتراك')
                    ->getStateUsing(fn (CohortMember $r) => self::stateLabel($r)),
            ])
            ->filters([
                SelectFilter::make('teacher')->label('الأستاذ')->searchable()
                    ->options(fn () => User::whereIn('id', StudyCohort::select('teacher_id'))->orderBy('name')->get(['id', 'name', 'teacher_id'])
                        ->mapWithKeys(fn (User $t) => [$t->id => ReceiptResource::teacherLabel($t)])->all())
                    ->query(fn (Builder $query, array $data) => filled($data['value'] ?? null)
                        ? $query->whereIn('cohort_id', StudyCohort::where('teacher_id', $data['value'])->select('id')) : $query),
                SelectFilter::make('cohort_id')->label('الفوج')->searchable()
                    ->options(fn () => StudyCohort::has('members')->with('teacher:id,name,teacher_id')->orderBy('teacher_id')->orderBy('id')->get(['id', 'name', 'teacher_id'])
                        ->mapWithKeys(fn (StudyCohort $c) => [$c->id => self::cohortTitle($c)])->all()),
                SelectFilter::make('state')->label('نوع الاشتراك')->options(self::STATES)
                    ->query(fn (Builder $query, array $data) => self::whereState($query, $data['value'] ?? null)),
            ])
            ->recordActions([
                Action::make('receipt')->label('آخر وصل')->icon(Heroicon::OutlinedReceiptPercent)->color('gray')
                    ->visible(fn (CohortMember $record) => $record->last_receipt_id !== null)
                    ->url(fn (CohortMember $record) => ReceiptResource::getUrl('view', ['record' => $record->last_receipt_id])),
            ]);
    }

    private static function cohortTitle(?StudyCohort $cohort): string
    {
        return $cohort
            ? (ReceiptResource::teacherLabel($cohort->teacher) ?? 'بلا أستاذ') . ' ← ' . CohortNumber::label($cohort) . ": {$cohort->name}"
            : 'فوج محذوف';
    }

    private static function cohortGroup(): Group
    {
        $summaries = [];

        return Group::make('cohort')
            ->label('الأستاذ والفوج')
            ->titlePrefixedWithLabel(false)
            ->collapsible()
            ->getKeyFromRecordUsing(fn (CohortMember $record) => (string) $record->cohort_id)
            ->getTitleFromRecordUsing(fn (CohortMember $record) => self::cohortTitle($record->cohort))
            ->getDescriptionFromRecordUsing(function (CohortMember $record) use (&$summaries) {
                return $summaries[$record->cohort_id] ??= CohortMember::where('cohort_id', $record->cohort_id)->get()
                    ->countBy(fn (CohortMember $m) => self::state($m))
                    ->sortBy(fn (int $n, string $state) => array_search($state, array_keys(self::STATES), true))
                    ->map(fn (int $n, string $state) => self::STATES[$state] . ": {$n}")->implode(' · ');
            })
            ->orderQueryUsing(fn (Builder $query, string $direction) => $query
                ->orderByRaw('(select u.name from study_cohorts c join users u on u.id = c.teacher_id where c.id = cohort_members.cohort_id) ' . ($direction === 'desc' ? 'desc' : 'asc'))
                ->orderBy('cohort_id')->orderBy('status')->orderBy('package_type')->orderBy('id'))
            ->scopeQueryByKeyUsing(fn (Builder $query, ?string $key) => $query->where('cohort_id', (int) $key));
    }

    /** The same rules as state(), for the filter. */
    private static function whereState(Builder $query, ?string $state): Builder
    {
        $running = fn (Builder $q) => $q->where('status', 'active')->where(fn (Builder $q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now()));
        $library = fn (Builder $q) => $q->where('library_access', true)->where(fn (Builder $q) => $q->whereNull('library_ends_at')->orWhere('library_ends_at', '>', now()));

        return match ($state) {
            'waiting' => $query->where('status', 'pending'),
            'ended' => $query->where('status', '!=', 'pending')->where('ends_at', '<=', now()),
            'cancelled' => $query->whereNotIn('status', ['pending', 'active'])->where(fn (Builder $q) => $q->whereNull('ends_at')->orWhere('ends_at', '>', now())),
            'both' => $query->where($running)->where($library)->where('live_access', true),
            'library' => $query->where($running)->where($library)->where('live_access', false),
            'live' => $query->where($running)->whereNot($library),
            default => $query,
        };
    }

    public static function getPages(): array
    {
        return ['index' => Pages\ListSubscriptions::route('/')];
    }
}
