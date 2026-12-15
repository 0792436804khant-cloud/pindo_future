<?php

namespace App\Jobs;

use App\Models\ClassroomSession;
use App\Services\Streaming\ServerRecordingService;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;

/** Asks LiveKit to finish the recording of a class that has ended. */
class StopServerRecordingJob implements ShouldQueue
{
    use Dispatchable, InteractsWithQueue, Queueable;

    public int $tries = 3;

    public int $timeout = 60;

    public function __construct(public int $sessionId)
    {
        $this->onQueue('high-priority');
    }

    public function handle(ServerRecordingService $recordings): void
    {
        $session = ClassroomSession::find($this->sessionId);
        if ($session) {
            $recordings->stop($session);
        }
    }
}
