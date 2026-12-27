<?php

namespace App\Services\Library;

use App\Models\User;
use App\Services\Admin\AdminActionException;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use RuntimeException;

/**
 * A long video arrives in parts, kept on the container's own disk until the last one, then joined
 * into one file on the recordings disk. One folder per upload: "<teacher>_<upload id>".
 */
class ChunkedUploads
{
    private const FOLDER = 'chunked_uploads';

    public function __construct(private readonly StorageSpace $space) {}

    /**
     * @param array<string, mixed> $details kept with the upload until it is finished
     * @return string upload id
     */
    public function open(User $teacher, array $details, string $targetDisk): string
    {
        // The parts wait on one disk and the finished video goes to another.
        $this->space->assertRoomFor((int) $details['total_size_bytes'], $targetDisk);
        $this->space->assertRoomFor((int) $details['total_size_bytes'], 'local');

        $mine = $this->foldersOf($teacher);
        if (count($mine) >= (int) config('uploads.open_per_teacher')) {
            // Uploads that stopped (closed page, dead phone) make room for the new one.
            foreach ($mine as $folder) {
                if ($this->lastActivity($folder) < now()->subHours(2)->getTimestamp()) {
                    Storage::disk('local')->deleteDirectory($folder);
                }
            }
            if (count($this->foldersOf($teacher)) >= (int) config('uploads.open_per_teacher')) {
                throw new AdminActionException('لديك عدة فيديوهات قيد الرفع. انتظر انتهاء أحدها ثم أعد المحاولة.');
            }
        }

        $uploadId = 'UPL_' . strtoupper(Str::random(16));
        Storage::disk('local')->put($this->folder($teacher, $uploadId) . '/manifest.json', json_encode(
            $details + ['upload_id' => $uploadId, 'teacher_id' => $teacher->id, 'created_at' => now()->toIso8601String()],
        ));

        return $uploadId;
    }

    /** @return array<string, mixed>|null */
    public function details(User $teacher, string $uploadId): ?array
    {
        if (! preg_match('/^[A-Za-z0-9_-]{8,64}$/', $uploadId)) {
            return null;
        }
        $file = $this->folder($teacher, $uploadId) . '/manifest.json';
        $details = Storage::disk('local')->exists($file) ? json_decode((string) Storage::disk('local')->get($file), true) : null;

        return is_array($details) && (int) ($details['teacher_id'] ?? 0) === (int) $teacher->id ? $details : null;
    }

    public function addPart(User $teacher, array $details, int $index, UploadedFile $part): void
    {
        $total = (int) $details['total_chunks'];
        if ($index >= $total) {
            throw new AdminActionException('رقم الجزء خارج حدود الفيديو.');
        }
        // A part that is not the announced size would only be noticed at the very end.
        if (! empty($details['exact_parts'])) {
            $size = (int) $details['chunk_size_bytes'];
            $expected = $index === $total - 1 ? (int) $details['total_size_bytes'] - $size * ($total - 1) : $size;
            if ($part->getSize() !== $expected) {
                throw new AdminActionException('وصل جزء من الفيديو ناقصاً. أعد إرساله.', 408);
            }
        }

        // Written next to its place first, so a connection that drops never leaves half a part.
        $folder = $this->folder($teacher, $details['upload_id']);
        $temporary = "incoming_{$index}_" . Str::random(6);
        if (Storage::disk('local')->putFileAs($folder, $part, $temporary) === false
            || ! Storage::disk('local')->move("{$folder}/{$temporary}", "{$folder}/part_{$index}.bin")) {
            throw new RuntimeException('Could not store a video part.');
        }
    }

    /** @return list<int> parts that have not arrived */
    public function missingParts(User $teacher, array $details): array
    {
        $folder = $this->folder($teacher, $details['upload_id']);

        return array_values(array_filter(
            range(0, max(0, (int) $details['total_chunks'] - 1)),
            fn (int $i) => ! Storage::disk('local')->exists("{$folder}/part_{$i}.bin"),
        ));
    }

    public function receivedBytes(User $teacher, array $details): int
    {
        $folder = $this->folder($teacher, $details['upload_id']);
        $bytes = 0;
        for ($i = 0; $i < (int) $details['total_chunks']; $i++) {
            $bytes += (int) Storage::disk('local')->size("{$folder}/part_{$i}.bin");
        }

        return $bytes;
    }

    /**
     * Joins the parts into the final file. The parts stay until {@see forget()}, so a failure here
     * never costs the teacher the upload. @return int size of the file
     */
    public function join(User $teacher, array $details, string $disk, string $path): int
    {
        $this->space->assertRoomFor((int) $details['total_size_bytes'], $disk);
        $local = config("filesystems.disks.{$disk}.driver") === 'local';
        if ($local) {
            // Straight onto the volume: no second copy of the whole video.
            Storage::disk($disk)->makeDirectory(dirname($path));
            $working = Storage::disk($disk)->path($path) . '.part';
        } else {
            $working = (string) tempnam(sys_get_temp_dir(), 'pindo_video_');
        }

        try {
            $size = $this->writeParts($teacher, $details, $working);
            if ($local) {
                if (! rename($working, Storage::disk($disk)->path($path))) {
                    throw new RuntimeException('Could not put the video in its place.');
                }
            } else {
                $file = fopen($working, 'rb');
                if ($file === false || ! Storage::disk($disk)->writeStream($path, $file)) {
                    throw new RuntimeException('Could not send the video to the object storage.');
                }
                if (is_resource($file)) {
                    fclose($file);
                }
            }

            return $size;
        } finally {
            if (is_file($working)) {
                @unlink($working);
            }
        }
    }

    public function forget(User $teacher, string $uploadId): void
    {
        Storage::disk('local')->deleteDirectory($this->folder($teacher, $uploadId));
    }

    /** Uploads that received nothing for days. @return int removed */
    public function removeAbandoned(): int
    {
        $cutoff = now()->subHours((int) config('uploads.abandoned_after_hours'))->getTimestamp();
        $removed = 0;
        foreach (Storage::disk('local')->directories(self::FOLDER) as $folder) {
            if ($this->lastActivity($folder) < $cutoff) {
                Storage::disk('local')->deleteDirectory($folder);
                $removed++;
            }
        }

        return $removed;
    }

    private function writeParts(User $teacher, array $details, string $working): int
    {
        $out = fopen($working, 'wb');
        if ($out === false) {
            throw new RuntimeException('Could not open the file of the video.');
        }
        try {
            $folder = $this->folder($teacher, $details['upload_id']);
            $size = 0;
            for ($i = 0; $i < (int) $details['total_chunks']; $i++) {
                $part = Storage::disk('local')->readStream("{$folder}/part_{$i}.bin");
                if (! is_resource($part)) {
                    throw new RuntimeException("Part {$i} of the video cannot be read.");
                }
                $copied = stream_copy_to_stream($part, $out);
                $partSize = (int) fstat($part)['size'];
                fclose($part);
                if ($copied !== $partSize) {
                    throw new RuntimeException('The disk is full: the video was not written completely.');
                }
                $size += $copied;
            }
            if (! fflush($out)) {
                throw new RuntimeException('The disk is full: the video was not written completely.');
            }

            return $size;
        } finally {
            fclose($out);
        }
    }

    private function folder(User $teacher, string $uploadId): string
    {
        return self::FOLDER . "/{$teacher->id}_{$uploadId}";
    }

    /** @return list<string> */
    private function foldersOf(User $teacher): array
    {
        return array_values(array_filter(
            Storage::disk('local')->directories(self::FOLDER),
            fn (string $folder) => str_starts_with(basename($folder), "{$teacher->id}_"),
        ));
    }

    private function lastActivity(string $folder): int
    {
        $times = array_map(fn (string $file) => Storage::disk('local')->lastModified($file), Storage::disk('local')->files($folder));

        return $times === [] ? 0 : max($times);
    }
}
