<?php

namespace App\Filament\Resources\Materials;

use App\Filament\Concerns\ContentActions;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\CohortMaterial;
use BackedEnum;
use Filament\Resources\Resource;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use Illuminate\Database\Eloquent\Builder;
use UnitEnum;

/** PDF and documents shared with cohorts. */
class MaterialResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'library.view';

    protected static ?string $managePermission = null;

    protected static ?string $model = CohortMaterial::class;

    protected static ?string $slug = 'materials';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedDocumentText;

    protected static string | UnitEnum | null $navigationGroup = 'التعليم والمحتوى';

    protected static ?string $navigationLabel = 'ملفات الأفواج';

    protected static ?string $modelLabel = 'ملف';

    protected static ?string $pluralModelLabel = 'ملفات الأفواج';

    protected static ?int $navigationSort = 3;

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
                TextColumn::make('file_type')->label('النوع')->badge()->color('gray'),
                TextColumn::make('file_size_bytes')->label('الحجم')
                    ->formatStateUsing(fn ($state) => $state ? round($state / 1048576, 1) . ' MB' : '—')->toggleable(),
                TextColumn::make('downloads_count')->label('التحميلات')->sortable(),
                IconColumn::make('is_published')->label('منشور')->boolean(),
                TextColumn::make('created_at')->label('التاريخ')->date('Y-m-d')->sortable(),
            ])
            ->filters([TernaryFilter::make('is_published')->label('منشور')])
            ->recordActions([ContentActions::togglePublished('library.manage', 'is_published', 'material')]);
    }

    public static function getPages(): array
    {
        return ['index' => Pages\ListMaterials::route('/')];
    }
}
