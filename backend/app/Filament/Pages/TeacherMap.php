<?php

namespace App\Filament\Pages;

use App\Filament\Concerns\AdminGate;
use App\Services\Admin\GeoStatsService;
use App\Services\BilingualTaxonomyService;
use BackedEnum;
use Filament\Pages\Page;
use Filament\Support\Enums\Width;
use Filament\Support\Icons\Heroicon;
use UnitEnum;

/** Map: teachers and students per wilaya (69), teachers by commune. */
class TeacherMap extends Page
{
    protected string $view = 'filament.pages.teacher-map';

    protected static ?string $slug = 'map';

    protected static string | BackedEnum | null $navigationIcon = Heroicon::OutlinedMap;

    protected static string | UnitEnum | null $navigationGroup = 'التحليلات';

    protected static ?string $navigationLabel = 'الخريطة';

    protected static ?string $title = 'خريطة الأساتذة والتلاميذ';

    protected static ?int $navigationSort = 1;

    protected Width | string | null $maxContentWidth = Width::Full;

    public static function canAccess(): bool
    {
        return AdminGate::allows('map.view');
    }

    protected function getViewData(): array
    {
        $geo = app(GeoStatsService::class);
        $staff = AdminGate::user();
        $students = $geo->studentsByWilaya($staff);
        $names = array_map(fn ($w) => $w[1], BilingualTaxonomyService::WILAYAS);

        return [
            'mapData' => [
                'teachers' => $geo->teachersByWilaya($staff),
                'students' => $students['by_wilaya'],
                'hiddenStudents' => $students['hidden'],
                'kMin' => GeoStatsService::K_MIN,
                'communes' => $geo->teacherCommunes($staff),
                'names' => $names,
                'geojson' => asset('control-assets/geo/wilayas.geojson'),
            ],
            'summary' => [
                'teachers' => array_sum($geo->teachersByWilaya($staff)),
                'students' => $students['total'],
                'otherStudents' => $students['other'],
                'withoutCommune' => $geo->verifiedTeachersWithoutCommune($staff),
            ],
        ];
    }
}
