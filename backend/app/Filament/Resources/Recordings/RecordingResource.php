<?php

namespace App\Filament\Resources\Recordings;

use App\Filament\Concerns\ContentActions;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\SessionRecording;
use BackedEnum;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** Recorded lessons of the digital library. */
class RecordingResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'library.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = SessionRecording::class;

    protected static ?string $slug = 'recordings';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedFilm;

    protected static string | UnitEnum | null $navigationGroup = 'التعليم والمحتوى';

    protected static ?string $navigationLabel = 'التسجيلات';

    protected static ?string $modelLabel = 'تسجيل';

    protected static ?string $pluralModelLabel = 'التسجيلات';

    protected static ?int $navigationSort = 2;

    protected static bool $isGloballySearchable = false;

    public static function getEloquentQuery(): Builder
    {
        return parent::getEloquentQuery()->with(['teacher:id,name', 'cohort:id,name']);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('created_at', 'desc')
            ->columns([
                TextColumn::make('title')->label('العنوان')->searchable()->weight('bold')->limit(40),
                TextColumn::make('teacher.name')->label('الأستاذ')->searchable(),
                TextColumn::make('cohort.name')->label('الفوج')->placeholder('—')->limit(25),
                TextColumn::make('duration_seconds')->label('المدة')
                    ->formatStateUsing(fn ($state) => $state ? gmdate($state >= 3600 ? 'G:i:s' : 'i:s', (int) $state) : '—'),
                TextColumn::make('file_size_bytes')->label('الحجم')
                    ->formatStateUsing(fn ($state) => $state ? round($state / 1048576) . ' MB' : '—')->toggleable(),
                TextColumn::make('views_count')->label('المشاهدات')->sortable(),
                IconColumn::make('is_published')->label('منشور')->boolean(),
                TextColumn::make('created_at')->label('التاريخ')->date('Y-m-d')->sortable(),
            ])
            ->filters([TernaryFilter::make('is_published')->label('منشور')])
            ->recordActions([ContentActions::togglePublished('library.manage', 'is_published', 'recording')]);
    }

    public static function getPages(): array
    {
        return ['index' => Pages\ListRecordings::route('/')];
    }
}
