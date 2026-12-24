<?php

namespace App\Filament\Resources\MediaServers\Widgets;

use App\Filament\Resources\MediaServers\MediaServerResource;
use App\Models\ClassroomSession;
use Filament\Tables\Columns\TextColumn;
use Filament\Tables\Table;
use Filament\Widgets\TableWidget;

/** Which class is on which server now. The system chose; this only shows it. */
class RunningClasses extends TableWidget
{
    protected int | string | array $columnSpan = 'full';

    public static function canView(): bool
    {
        return MediaServerResource::canViewAny();
    }

    public function table(Table $table): Table
    {
        return $table
            ->heading('أين توجد الحصص الآن')
            ->query(ClassroomSession::query()->where('media_seats', '>', 0)->with(['teacher:id,name', 'mediaServer:id,name']))
            ->defaultSort('media_assigned_at', 'desc')
            ->poll('10s')
            ->paginated([10, 25])
            ->columns([
                TextColumn::make('title')->label('الحصة')->weight('bold')->description(fn (ClassroomSession $r) => $r->teacher?->name),
                TextColumn::make('server')->label('الخادم')->badge()
                    ->getStateUsing(fn (ClassroomSession $r) => $r->mediaServer?->name ?? 'الخادم الحالي')
                    ->color(fn (ClassroomSession $r) => $r->media_server_id ? 'primary' : 'gray'),
                TextColumn::make('media_seats')->label('أماكن محجوزة'),
                TextColumn::make('live_participants_count')->label('متصلون الآن'),
                TextColumn::make('media_assigned_at')->label('فُتحت')->since(),
            ])
            ->emptyStateHeading('لا توجد حصص جارية')
            ->emptyStateDescription('تظهر هنا كل حصة عندما يفتح الأستاذ اللايف.');
    }
}
