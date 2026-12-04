<?php

namespace App\Console\Commands;

use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Illuminate\Support\Facades\Storage;

class CleanupLoadTestDataCommand extends Command
{
    protected $signature = 'pindo:cleanup-loadtest {--force : Skip confirmation prompt}';

    protected $description = 'Remove all synthetic @loadtest.local accounts, cohorts, sessions, recordings, messages, and tokens.';

    public function handle(): int
    {
        if (! $this->option('force') && ! $this->confirm('Delete all @loadtest.local synthetic load-test records?')) {
            return self::SUCCESS;
        }

        DB::transaction(function () {
            $ltUserIds = DB::table('users')
                ->where('email', 'like', '%@loadtest.local')
                ->pluck('id')
                ->all();

            if (! empty($ltUserIds)) {
                foreach (array_chunk($ltUserIds, 500) as $chunk) {
                    DB::table('personal_access_tokens')
                        ->where('tokenable_type', \App\Models\User::class)
                        ->whereIn('tokenable_id', $chunk)
                        ->delete();
                    DB::table('role_user')->whereIn('user_id', $chunk)->delete();
                }
            }

            if (Schema::hasTable('session_recordings')) {
                DB::table('session_recordings')->where('recording_code', 'like', 'LT_REC_%')->delete();
            }
            if (Schema::hasTable('classroom_messages')) {
                DB::table('classroom_messages')->where('session_id', 'like', 'LOADTEST_%')->delete();
            }
            if (Schema::hasTable('classroom_attendances')) {
                DB::table('classroom_attendances')->where('session_id', 'like', 'LOADTEST_%')->delete();
            }
            if (Schema::hasTable('classroom_sessions')) {
                DB::table('classroom_sessions')->where('session_id', 'like', 'LOADTEST_%')->delete();
            }
            if (Schema::hasTable('study_cohorts')) {
                DB::table('study_cohorts')->where('cohort_code', 'like', 'LOADTEST-%')->delete();
            }
            if (! empty($ltUserIds)) {
                foreach (array_chunk($ltUserIds, 500) as $chunk) {
                    DB::table('users')->whereIn('id', $chunk)->delete();
                }
            }
        });

        Storage::disk('local')->delete('loadtest_manifest.json');
        $this->info('🧹 Cleaned all @loadtest.local synthetic data cleanly.');
        return self::SUCCESS;
    }
}
