<?php

namespace App\Services;

use App\Models\CaseMessage;
use App\Models\ClassroomSession;
use App\Models\CohortChatMessage;
use App\Models\CohortMaterial;
use App\Models\Order;
use App\Models\SessionRecording;
use App\Models\StudyCohort;
use App\Models\User;
use App\Models\Institution;
use App\Models\TeacherVerification;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * Uploaded files live on disk while their rows live in the database. Database rows disappear by
 * cascade (deleting a cohort removes its recordings, materials and chat), but the files stay.
 * This removes the files together with what owns them, and finds files nothing points to anymore.
 *
 * Payment receipts are financial records: they go only with the payer's account.
 */
class MediaCleanupService
{
    /** Folders on the public disk that hold uploads. */
    public const FOLDERS = ['receipts', 'recordings', 'materials', 'chat_media', 'chat_files'];

    /** Files younger than this are never treated as left over (an upload may still be saving its row). */
    public const GRACE_HOURS = 48;

    /** @return array<string, list<string>> disk => paths */
    public function filesOfCohort(StudyCohort $cohort): array
    {
        return $this->merge(
            $this->recordingFiles(SessionRecording::where('cohort_id', $cohort->id)),
            ['public' => CohortMaterial::where('cohort_id', $cohort->id)->pluck('file_path')->all()],
            ['public' => $this->chatFiles(CohortChatMessage::where('cohort_id', $cohort->id))],
        );
    }

    /** @return array<string, list<string>> */
    public function filesOfSession(ClassroomSession $session): array
    {
        return $this->recordingFiles(SessionRecording::where('classroom_session_id', $session->id));
    }

    /** Everything that disappears with the account: own chat uploads, receipts, and a teacher's cohorts. */
    public function filesOfUser(User $user): array
    {
        $sets = [
            ['public' => $this->chatFiles(CohortChatMessage::where('sender_id', $user->id))],
            ['public' => Order::where('user_id', $user->id)->whereNotNull('receipt_image_path')->pluck('receipt_image_path')->all()],
            ['public' => CaseMessage::imagesOf($user)],
            ['public' => array_filter([$user->avatar_path])],
            ['public' => TeacherVerification::where('teacher_id', $user->id)->get()->flatMap(fn (TeacherVerification $v) => [$v->id_document_path, $v->proof_path])->filter()->values()->all()],
            ['public' => Institution::where('owner_id', $user->id)->whereNotNull('id_document_path')->pluck('id_document_path')->all()],
            $this->recordingFiles(SessionRecording::where('teacher_id', $user->id)),
        ];
        foreach (StudyCohort::where('teacher_id', $user->id)->get() as $cohort) {
            $sets[] = $this->filesOfCohort($cohort);
        }

        return $this->merge(...$sets);
    }

    /**
     * Deletes the files once the surrounding transaction (if any) has committed, so a rolled-back
     * delete never loses files. @param array<string, list<string>> $files
     */
    public function deleteAfterCommit(array $files): void
    {
        $files = array_filter($files);
        if ($files === []) {
            return;
        }

        DB::afterCommit(function () use ($files) {
            foreach ($files as $disk => $paths) {
                try {
                    Storage::disk($disk)->delete($paths);
                } catch (\Throwable $e) {
                    report($e);
                }
            }
        });
    }

    /**
     * Files in the upload folders that no row points to, older than {@see GRACE_HOURS}.
     *
     * @return list<array{path: string, size: int}>
     */
    public function leftOverFiles(): array
    {
        $disk = Storage::disk('public');
        $used = array_flip($this->referencedPublicFiles());
        $cutoff = now()->subHours(self::GRACE_HOURS)->getTimestamp();

        $leftOver = [];
        foreach (self::FOLDERS as $folder) {
            if (! $disk->exists($folder)) {
                continue;
            }
            foreach ($disk->allFiles($folder) as $path) {
                if (isset($used[$path]) || basename($path)[0] === '.') {
                    continue;
                }
                if ($disk->lastModified($path) > $cutoff) {
                    continue;
                }
                $leftOver[] = ['path' => $path, 'size' => (int) $disk->size($path)];
            }
        }

        return $leftOver;
    }

    /** Abandoned chunked video uploads (local disk) older than the grace period. @return list<string> */
    public function staleUploadFolders(): array
    {
        $disk = Storage::disk('local');
        if (! $disk->exists('chunked_uploads')) {
            return [];
        }
        $cutoff = now()->subHours(self::GRACE_HOURS)->getTimestamp();

        return array_values(array_filter(
            $disk->directories('chunked_uploads'),
            function (string $dir) use ($disk, $cutoff) {
                $times = array_map(fn ($f) => $disk->lastModified($f), $disk->allFiles($dir));

                return ($times === [] ? 0 : max($times)) <= $cutoff;
            },
        ));
    }

    /** @return array{files: list<array{path: string, size: int}>, folders: list<string>, bytes: int} */
    public function leftOverReport(): array
    {
        $files = $this->leftOverFiles();

        return ['files' => $files, 'folders' => $this->staleUploadFolders(), 'bytes' => array_sum(array_column($files, 'size'))];
    }

    /**
     * Removes what {@see leftOverReport()} finds, re-checked at this moment.
     *
     * @return array{files: int, folders: int, bytes: int}
     */
    public function removeLeftOvers(): array
    {
        $report = $this->leftOverReport();
        Storage::disk('public')->delete(array_column($report['files'], 'path'));
        foreach ($report['folders'] as $folder) {
            Storage::disk('local')->deleteDirectory($folder);
        }

        return ['files' => count($report['files']), 'folders' => count($report['folders']), 'bytes' => $report['bytes']];
    }

    /** @return list<string> public-disk paths still used by a row */
    private function referencedPublicFiles(): array
    {
        $paths = array_merge(
            Order::whereNotNull('receipt_image_path')->pluck('receipt_image_path')->all(),
            CaseMessage::whereNotNull('image_path')->pluck('image_path')->all(),
            CohortMaterial::whereNotNull('file_path')->pluck('file_path')->all(),
            SessionRecording::whereNotNull('video_storage_path')
                ->where(fn ($q) => $q->whereNull('storage_disk')->orWhere('storage_disk', 'public'))
                ->pluck('video_storage_path')->all(),
            $this->chatFiles(CohortChatMessage::query()),
        );

        return array_values(array_unique(array_filter(array_map([$this, 'normalize'], $paths))));
    }

    /** @return array<string, list<string>> */
    private function recordingFiles($query): array
    {
        $files = [];
        foreach ($query->whereNotNull('video_storage_path')->get(['video_storage_path', 'storage_disk']) as $recording) {
            $files[$recording->storage_disk ?: 'public'][] = $recording->video_storage_path;
        }

        return $files;
    }

    /** @return array<string, list<string>> */
    public function filesOfChatMessage(CohortChatMessage $message): array
    {
        return ['public' => $this->chatFiles(CohortChatMessage::whereKey($message->id))];
    }

    /** Uploaded chat images/files are stored as "/storage/chat_media/x.png"; links to other sites are not files. */
    private function chatFiles($query): array
    {
        $paths = [];
        foreach ($query->where(fn ($q) => $q->whereNotNull('image_url')->orWhereNotNull('link_url'))->get(['image_url', 'link_url']) as $message) {
            foreach ([$message->image_url, $message->link_url] as $url) {
                $path = $this->normalize((string) $url);
                if ($path !== null && (str_starts_with($path, 'chat_media/') || str_starts_with($path, 'chat_files/'))) {
                    $paths[] = $path;
                }
            }
        }

        return $paths;
    }

    /** "/storage/receipts/a.png", "public/receipts/a.png" or a full URL on this site → "receipts/a.png". */
    private function normalize(?string $path): ?string
    {
        if ($path === null || trim($path) === '') {
            return null;
        }
        $path = trim($path);
        if (Str::startsWith($path, ['http://', 'https://'])) {
            $urlPath = (string) parse_url($path, PHP_URL_PATH);
            if (! str_contains($urlPath, '/storage/')) {
                return null; // another site
            }
            $path = Str::after($urlPath, '/storage/');
        }
        $path = ltrim($path, '/');
        foreach (['storage/', 'public/'] as $prefix) {
            if (str_starts_with($path, $prefix)) {
                $path = substr($path, strlen($prefix));
            }
        }

        return str_contains($path, '..') ? null : $path;
    }

    /** @param array<string, list<string>> ...$sets @return array<string, list<string>> */
    private function merge(array ...$sets): array
    {
        $out = [];
        foreach ($sets as $set) {
            foreach ($set as $disk => $paths) {
                foreach ($paths as $path) {
                    $normalized = $this->normalize((string) $path);
                    if ($normalized !== null) {
                        $out[$disk][] = $normalized;
                    }
                }
            }
        }

        return array_map(fn ($p) => array_values(array_unique($p)), $out);
    }
}
