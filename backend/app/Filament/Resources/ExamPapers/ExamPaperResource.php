<?php

namespace App\Filament\Resources\ExamPapers;

use App\Filament\Concerns\ContentActions;
use App\Filament\Concerns\GuardsWithPermissions;
use App\Models\ExamPaper;
use BackedEnum;
use Filament\Actions\EditAction;
use Filament\Forms\Components\Select;
use Filament\Forms\Components\Textarea;
use Filament\Forms\Components\TextInput;
use Filament\Forms\Components\Toggle;
use Filament\Resources\Resource;
use Filament\Schemas\Components\Section;
use Filament\Schemas\Schema;
use Filament\Support\Icons\Heroicon;
use Filament\Tables\Columns\IconColumn;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Filters\SelectFilter;
use Filament\Tables\Filters\TernaryFilter;
use Filament\Tables\Table;
use UnitEnum;

/** National BEM / BAC exam bank. */
class ExamPaperResource extends Resource
{
    use GuardsWithPermissions;

    protected static string $viewPermission = 'exams.view';

    protected static ?string $managePermission = 'exams.manage';

    protected static ?string $model = ExamPaper::class;

    protected static ?string $slug = 'exam-papers';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedBookOpen;

    protected static string | UnitEnum | null $navigationGroup = 'التعليم والمحتوى';

    protected static ?string $navigationLabel = 'بنك الامتحانات';

    protected static ?string $modelLabel = 'موضوع امتحان';

    protected static ?string $pluralModelLabel = 'بنك الامتحانات';

    protected static ?int $navigationSort = 4;

    protected static bool $isGloballySearchable = false;

    public static function form(Schema $schema): Schema
    {
        return $schema->components([
            Section::make('الموضوع')->columns(3)->columnSpanFull()->schema([
                TextInput::make('title')->label('العنوان')->required()->maxLength(255)->columnSpan(3),
                Select::make('cycle')->label('الامتحان')->options(['bac' => 'البكالوريا (BAC)', 'bem' => 'شهادة التعليم المتوسط (BEM)'])->required(),
                TextInput::make('stream')->label('الشعبة')->maxLength(100),
                TextInput::make('subject')->label('رمز المادة')->required()->maxLength(60),
                TextInput::make('subject_name_ar')->label('المادة بالعربية')->required()->maxLength(120),
                TextInput::make('year')->label('السنة')->numeric()->required()->minValue(1990)->maxValue((int) date('Y')),
                Select::make('session_type')->label('الدورة')->options(['main' => 'عادية', 'exceptional' => 'استثنائية'])->default('main')->required(),
                TextInput::make('option_number')->label('رقم الموضوع')->numeric()->required()->default(1)->minValue(1)->maxValue(4),
                TextInput::make('duration_minutes')->label('المدة (دقيقة)')->numeric()->required()->default(180)->minValue(30)->maxValue(360),
                TextInput::make('coefficient')->label('المعامل')->numeric()->required()->default(5)->minValue(1)->maxValue(10),
                TextInput::make('total_score')->label('العلامة الكاملة')->numeric()->required()->default(20)->minValue(1)->maxValue(100),
                Select::make('difficulty_level')->label('الصعوبة')->options(['easy' => 'سهل', 'medium' => 'متوسط', 'hard' => 'صعب'])->default('medium')->required(),
                TextInput::make('exercise_count')->label('عدد التمارين')->numeric()->required()->default(4)->minValue(1)->maxValue(10),
            ]),
            Section::make('الملفات')->columns(2)->columnSpanFull()->schema([
                TextInput::make('paper_pdf_url')->label('رابط الموضوع PDF')->url()->required()->maxLength(500),
                TextInput::make('solution_pdf_url')->label('رابط الحل PDF')->url()->maxLength(500),
                Textarea::make('description')->label('وصف')->columnSpan(2)->maxLength(2000),
                Toggle::make('is_published')->label('منشور للتلاميذ')->default(true),
            ]),
        ]);
    }

    public static function table(Table $table): Table
    {
        return $table
            ->defaultSort('year', 'desc')
            ->columns([
                TextColumn::make('title')->label('العنوان')->searchable()->limit(45)->weight('bold'),
                TextColumn::make('cycle')->label('الامتحان')->badge()->formatStateUsing(fn ($state) => strtoupper((string) $state)),
                TextColumn::make('subject_name_ar')->label('المادة')->searchable(),
                TextColumn::make('stream')->label('الشعبة')->placeholder('—'),
                TextColumn::make('year')->label('السنة')->sortable(),
                TextColumn::make('views_count')->label('المشاهدات')->sortable(),
                IconColumn::make('is_published')->label('منشور')->boolean(),
            ])
            ->filters([
                SelectFilter::make('cycle')->label('الامتحان')->options(['bac' => 'BAC', 'bem' => 'BEM']),
                TernaryFilter::make('is_published')->label('منشور'),
            ])
            ->recordActions([EditAction::make(), ContentActions::togglePublished('exams.manage', 'is_published', 'exam')]);
    }

    public static function getPages(): array
    {
        return [
            'index' => Pages\ListExamPapers::route('/'),
            'create' => Pages\CreateExamPaper::route('/create'),
            'edit' => Pages\EditExamPaper::route('/{record}/edit'),
        ];
    }
}
