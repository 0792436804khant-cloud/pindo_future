<?php

namespace App\Jobs;

use App\Models\ClassroomSession;
use App\Services\Streaming\ServerRecordingService;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;
use Illuminate\Support\Facades\Log;
use Throwable;

/** Starts LiveKit's recording of a class once the teacher is in the room (from the webhook). */
class StartServerRecordingJob implements ShouldQueue
{
    use Dispatchable, InteractsWithQueue, Queueable;

    public int $tries = 3;

    public int $timeout = 60;

    public function __construct(public int $sessionId)
    {
        $this->onQueue('high-priority');
    }

    /** @return list<int> */
    public function backoff(): array
    {
        return [10, 30];
    }

    public function handle(ServerRecordingService $recordings): void
    {
        $session = ClassroomSession::find($this->sessionId);
        if ($session) {
            $recordings->start($session);
        }
    }

    public function failed(Throwable $exception): void
    {
        ClassroomSession::whereKey($this->sessionId)->update(['recording_status' => 'failed']);
        Log::error("Server recording of session #{$this->sessionId} could not start: {$exception->getMessage()}");
    }
}
