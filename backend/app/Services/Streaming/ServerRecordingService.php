<?php

namespace App\Services\Streaming;

use App\Jobs\ProcessVideoRecordingJob;
use App\Models\ClassroomSession;
use App\Models\SessionRecording;
use App\Services\Admin\PlatformSettings;
use App\Services\RecordingAnnouncer;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

/**
 * Records classes on LiveKit's servers (egress) instead of the teacher's device.
 *
 * The recording starts when the teacher joins the room and stops when the class ends. LiveKit
 * uploads one MP4 to the object storage; its `egress_ended` webhook then publishes the recording
 * in the cohort library like an uploaded one.
 */
class ServerRecordingService
{
    /** Platform setting: 1 sends classes back to the device recorder (fallback), 0 by default. */
    public const DEVICE_SETTING = 'live.device_recording';

    public const STATUS_RECORDING = 'recording';

    private const STATUS_NAMES = [
        0 => 'EGRESS_STARTING', 1 => 'EGRESS_ACTIVE', 2 => 'EGRESS_ENDING', 3 => 'EGRESS_COMPLETE',
        4 => 'EGRESS_FAILED', 5 => 'EGRESS_ABORTED', 6 => 'EGRESS_LIMIT_REACHED',
    ];

    public function __construct(
        private readonly LiveKitEgressService $egress,
        private readonly PlatformSettings $settings,
        private readonly RecordingAnnouncer $announcer,
        private readonly LiveKitTokenService $tokens,
    ) {}

    /** Whether recordings of this class are made by LiveKit rather than the teacher's device. */
    public function recordsOnServer(ClassroomSession $session): bool
    {
        // Our own servers record only when a recorder is installed on them; otherwise the teacher's
        // device records, as when the storage is missing.
        return (bool) ($session->settings['recording_enabled'] ?? false)
            && ($session->mediaServer?->supports_recording ?? true)
            && $this->isAvailable();
    }

    public function isAvailable(): bool
    {
        return (bool) config('streaming.recording.server')
            && $this->settings->int(self::DEVICE_SETTING) !== 1
            && $this->egress->isConfigured()
            && $this->storage() !== null;
    }

    /**
     * Starts recording the class unless it is already being recorded. Throws when LiveKit refuses,
     * after removing the empty recording, so the queued job can try again.
     */
    public function start(ClassroomSession $session): ?SessionRecording
    {
        if ($session->isEnded() || ! $this->recordsOnServer($session)) {
            return null;
        }

        $recording = DB::transaction(function () use ($session) {
            ClassroomSession::whereKey($session->id)->lockForUpdate()->first();
            $running = SessionRecording::where('classroom_session_id', $session->id)
                ->where('processing_status', self::STATUS_RECORDING)
                ->exists();
            if ($running) {
                return null;
            }

            $code = SessionRecording::generateUniqueRecordingCode();
            $folder = trim((string) config('streaming.recording.folder'), '/');

            return SessionRecording::create([
                'recording_code' => $code,
                'classroom_session_id' => $session->id,
                'cohort_id' => $session->cohort_id,
                'teacher_id' => $session->user_id,
                'title' => $session->title,
                'video_storage_path' => "{$folder}/{$session->user_id}/{$session->session_id}/{$code}.mp4",
                'storage_disk' => 's3',
                'save_mode' => 'server_recording',
                'mime_type' => 'video/mp4',
                'processing_status' => self::STATUS_RECORDING,
                'egress_status' => 'EGRESS_STARTING',
                'is_published' => false,
            ]);
        });

        if (! $recording) {
            return null;
        }

        try {
            $info = $this->egress->forSession($session)->startRoomRecording(
                $session->session_id,
                $this->templateUrl($session, $recording),
                $recording->video_storage_path,
                $this->storage(),
            );
        } catch (Throwable $e) {
            $recording->delete();
            Log::warning("Server recording of {$session->session_id} did not start: {$e->getMessage()}");
            throw $e;
        }

        $recording->update([
            'egress_id' => LiveKitEgressService::egressIdOf($info) ?: null,
            'egress_status' => $this->statusName($info['status'] ?? 'EGRESS_STARTING'),
        ]);

        return $recording;
    }

    /** Asks LiveKit to finish every recording of the class still running. */
    public function stop(ClassroomSession $session): void
    {
        $running = SessionRecording::where('classroom_session_id', $session->id)
            ->where('processing_status', self::STATUS_RECORDING)
            ->whereNotNull('egress_id')
            ->get();

        foreach ($running as $recording) {
            try {
                $this->egress->forSession($session)->stop($recording->egress_id);
                $recording->update(['egress_status' => 'EGRESS_ENDING']);
            } catch (Throwable $e) {
                // Already over (room closed): its egress_ended webhook settles the recording.
                Log::info("Stopping egress {$recording->egress_id}: {$e->getMessage()}");
            }
        }
    }

    /** Applies an egress webhook (`egress_started`, `egress_updated`, `egress_ended`). Safe to repeat. */
    public function handleEgressEvent(string $type, array $info): void
    {
        $egressId = LiveKitEgressService::egressIdOf($info);
        if ($egressId === '') {
            return;
        }
        $recording = SessionRecording::where('egress_id', $egressId)->first();
        if (! $recording || $recording->processing_status !== self::STATUS_RECORDING) {
            return;
        }

        $status = $this->statusName($info['status'] ?? '');
        if ($type !== 'egress_ended') {
            $recording->update(['egress_status' => $status]);

            return;
        }

        $file = $info['fileResults'][0] ?? $info['file_results'][0] ?? $info['file'] ?? [];
        $size = (int) ($file['size'] ?? 0);
        $saved = in_array($status, ['EGRESS_COMPLETE', 'EGRESS_LIMIT_REACHED'], true) && $size > 0;

        if (! $saved) {
            $recording->update([
                'processing_status' => 'failed',
                'egress_status' => $status,
                'egress_error' => Str::limit((string) ($info['error'] ?? ''), 490, ''),
            ]);

            return;
        }

        $filename = ltrim((string) ($file['filename'] ?? ''), '/');
        $recording->update([
            'video_storage_path' => $filename !== '' && ! str_contains($filename, '://') ? $filename : $recording->video_storage_path,
            'file_size_bytes' => $size,
            // LiveKit counts durations in nanoseconds.
            'duration_seconds' => intdiv((int) ($file['duration'] ?? 0), 1_000_000_000),
            'egress_status' => $status,
            'processing_status' => 'processing',
            'is_published' => true,
        ]);

        $this->announcer->announce($recording);
        ProcessVideoRecordingJob::dispatch($recording->id);
    }

    /**
     * Address of the recorder page. LiveKit adds its own token, which may not send data; ours lets
     * the page ask the teacher's app for the whiteboard, because a hidden participant's arrival is
     * never announced to the others.
     */
    private function templateUrl(ClassroomSession $session, SessionRecording $recording): string
    {
        $base = (string) config('streaming.recording.template_url');
        $token = $this->tokens->createRecorderToken($session, "recorder_{$recording->recording_code}");

        return $base . (str_contains($base, '?') ? '&' : '?') . 'rtoken=' . rawurlencode($token);
    }

    /** The S3 settings LiveKit uploads with, or null when the object storage is not set up. */
    private function storage(): ?array
    {
        $disk = (array) config('filesystems.disks.s3');
        $storage = [
            'key' => (string) ($disk['key'] ?? ''),
            'secret' => (string) ($disk['secret'] ?? ''),
            'region' => (string) ($disk['region'] ?? ''),
            'endpoint' => (string) ($disk['endpoint'] ?? ''),
            'bucket' => (string) ($disk['bucket'] ?? ''),
            'path_style' => filter_var(trim((string) ($disk['use_path_style_endpoint'] ?? '')), FILTER_VALIDATE_BOOLEAN),
        ];

        foreach (['key', 'secret', 'endpoint', 'bucket'] as $required) {
            if ($storage[$required] === '') {
                return null;
            }
        }

        return $storage;
    }

    private function statusName(mixed $status): string
    {
        return is_numeric($status) ? (self::STATUS_NAMES[(int) $status] ?? (string) $status) : (string) $status;
    }
}
