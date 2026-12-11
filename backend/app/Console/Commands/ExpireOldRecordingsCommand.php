<?php

namespace App\Console\Commands;

use App\Models\AppNotification;
use App\Models\SessionRecording;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\PlatformSettings;
use App\Services\MediaCleanupService;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\DB;

/**
 * Recording retention (control center → settings → «مدة بقاء تسجيلات الحصص», 0 = keep forever).
 *
 * A recording older than the retention period is deleted only after its teacher was warned at
 * least {@see NOTICE_DAYS} days before; recordings reaching the limit within those days are
 * announced to the teacher (one notification per teacher) so they can download them first.
 */
class ExpireOldRecordingsCommand extends Command
{
    public const NOTICE_DAYS = 7;

    protected $signature = 'pindo:expire-old-recordings';

    protected $description = 'Warn teachers about, then delete, recordings older than the retention period';

    public function handle(PlatformSettings $settings, MediaCleanupService $cleanup, AuditLogger $audit): int
    {
        $months = $settings->int('recordings.retention_months');
        if ($months <= 0) {
            $this->line('Recordings are kept forever (retention = 0).');

            return self::SUCCESS;
        }

        $cutoff = now()->subMonths($months);

        $warned = $this->warnTeachers($cutoff->copy()->addDays(self::NOTICE_DAYS), $months);

        $expired = SessionRecording::where('created_at', '<', $cutoff)
            ->whereNotNull('retention_warned_at')
            ->where('retention_warned_at', '<=', now()->subDays(self::NOTICE_DAYS))
            ->get();

        $bytes = 0;
        foreach ($expired as $recording) {
            DB::transaction(function () use ($recording, $cleanup, &$bytes) {
                if (! $recording->isExternalUrl()) {
                    $cleanup->deleteAfterCommit([$recording->storage_disk ?: 'public' => [$recording->video_storage_path]]);
                }
                $bytes += (int) $recording->file_size_bytes;
                $recording->delete();
            });
        }

        if ($expired->isNotEmpty()) {
            $audit->log('recordings.retention_deleted', after: [
                'count' => $expired->count(),
                'months' => $months,
                'recording_ids' => $expired->pluck('id')->take(200)->all(),
            ], permission: 'settings.manage');
        }

        $this->info(sprintf('Warned %d teachers; deleted %d recordings (%.1f MB).', $warned, $expired->count(), $bytes / 1048576));

        return self::SUCCESS;
    }

    /** One notification per teacher for recordings that will expire before [$until]. */
    private function warnTeachers(\DateTimeInterface $until, int $months): int
    {
        $due = SessionRecording::where('created_at', '<', $until)->whereNull('retention_warned_at')->get(['id', 'teacher_id', 'title', 'created_at']);
        if ($due->isEmpty()) {
            return 0;
        }

        foreach ($due->groupBy('teacher_id') as $teacherId => $recordings) {
            if ($teacherId) {
                $count = $recordings->count();
                AppNotification::create([
                    'user_id' => $teacherId,
                    'type' => 'recordings_expiring',
                    'title' => 'تسجيلات قديمة ستُحذف بعد ' . self::NOTICE_DAYS . ' أيام',
                    'body' => "مرّ على {$count} من تسجيلات حصصك أكثر من {$months} شهرًا، وستُحذف من المكتبة بعد "
                        . self::NOTICE_DAYS . ' أيام لتوفير مساحة التخزين. نزّل ما تريد الاحتفاظ به من مكتبتك قبل ذلك.',
                    'data' => ['recording_ids' => $recordings->pluck('id')->take(100)->all()],
                ]);
            }
        }

        SessionRecording::whereIn('id', $due->pluck('id'))->update(['retention_warned_at' => now()]);

        return $due->pluck('teacher_id')->filter()->unique()->count();
    }
}
