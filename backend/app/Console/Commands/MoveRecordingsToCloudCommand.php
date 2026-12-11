<?php

namespace App\Console\Commands;

use App\Models\SessionRecording;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;
use Throwable;

/**
 * Moves recordings kept on the Railway volume to the object storage (Hetzner, disk "s3").
 * Each file is copied, its size checked, the recording switched to the new storage, and only
 * then the volume copy removed. Safe to run again: moved recordings are skipped.
 */
class MoveRecordingsToCloudCommand extends Command
{
    protected $signature = 'pindo:move-recordings-to-cloud {--limit=0 : Stop after this many recordings}';

    protected $description = 'Move recordings from the server volume to the object storage';

    public function handle(): int
    {
        $bucket = (string) config('filesystems.disks.s3.bucket');
        if ($bucket === '' || (string) config('filesystems.disks.s3.key') === '') {
            $this->error('The object storage is not configured (AWS_BUCKET / AWS_ACCESS_KEY_ID).');

            return self::FAILURE;
        }

        $local = Storage::disk('public');
        $cloud = Storage::disk('s3');
        $limit = (int) $this->option('limit');
        $moved = 0;
        $bytes = 0;
        $failed = 0;

        $query = SessionRecording::whereNotNull('video_storage_path')
            ->where(fn ($q) => $q->whereNull('storage_disk')->orWhere('storage_disk', 'public'))
            ->orderBy('id');

        foreach ($query->cursor() as $recording) {
            if ($limit > 0 && $moved >= $limit) {
                break;
            }
            $path = ltrim((string) $recording->video_storage_path, '/');
            if ($recording->isExternalUrl() || ! $local->exists($path)) {
                continue;
            }

            try {
                $size = (int) $local->size($path);
                $stream = $local->readStream($path);
                $cloud->writeStream($path, $stream);
                if (is_resource($stream)) {
                    fclose($stream);
                }
                if ((int) $cloud->size($path) !== $size) {
                    throw new \RuntimeException('size mismatch after upload');
                }

                $recording->forceFill(['storage_disk' => 's3', 'video_storage_path' => $path])->save();
                $local->delete($path);
                $moved++;
                $bytes += $size;
                $this->line(sprintf('moved #%d %s (%.1f MB)', $recording->id, $path, $size / 1048576));
            } catch (Throwable $e) {
                $failed++;
                report($e);
                $this->warn(sprintf('kept #%d on the volume: %s', $recording->id, $e->getMessage()));
            }
        }

        $this->info(sprintf('Moved %d recordings (%.1f MB). %d failed and stay on the volume.', $moved, $bytes / 1048576, $failed));

        return $failed > 0 ? self::FAILURE : self::SUCCESS;
    }
}
