<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Support\Facades\DB;

return new class extends Migration
{
    /**
     * Every student gets a new, long guardian code: the old ones were five characters, and were
     * shown to other people (teachers, watermarks). Existing guardian links stay as they are; the
     * codes kept in them (often just the student's public number) are erased.
     */
    public function up(): void
    {
        $alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
        $group = function () use ($alphabet): string {
            $out = '';
            for ($i = 0; $i < 4; $i++) {
                $out .= $alphabet[random_int(0, strlen($alphabet) - 1)];
            }

            return $out;
        };

        DB::table('users')->where('role', 'student')->select('id')->orderBy('id')
            ->chunkById(500, function ($students) use ($group) {
                foreach ($students as $student) {
                    DB::table('users')->where('id', $student->id)
                        ->update(['guardian_link_code' => "PINDO-STU-{$group()}-{$group()}-{$group()}"]);
                }
            });

        DB::table('parent_student')->whereNotNull('linking_code')->update(['linking_code' => null]);
    }

    public function down(): void
    {
        // The old codes are gone on purpose.
    }
};
