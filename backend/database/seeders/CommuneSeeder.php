<?php

namespace Database\Seeders;

use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;

/**
 * The 1,541 Algerian communes of the 69 wilayas (geoalgeria dataset, see
 * database/data/GEOALGERIA_LICENSE.txt). Skipped when the table is already complete.
 */
class CommuneSeeder extends Seeder
{
    public function run(): void
    {
        $data = json_decode((string) file_get_contents(database_path('data/algeria_communes.json')), true);
        $rows = $data['rows'] ?? [];
        if ($rows === [] || DB::table('communes')->count() >= count($rows)) {
            return;
        }

        $records = array_map(fn (array $r) => [
            'id' => $r[0],
            'wilaya_code' => $r[1],
            'name_ar' => $r[2],
            'name_fr' => $r[3],
            'daira_fr' => $r[4],
            'postal_code' => $r[5],
            'latitude' => $r[6],
            'longitude' => $r[7],
        ], $rows);

        foreach (array_chunk($records, 300) as $chunk) {
            DB::table('communes')->upsert($chunk, ['id'], ['wilaya_code', 'name_ar', 'name_fr', 'daira_fr', 'postal_code', 'latitude', 'longitude']);
        }
    }
}
