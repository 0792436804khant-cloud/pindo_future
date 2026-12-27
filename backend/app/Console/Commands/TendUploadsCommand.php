<?php

namespace App\Console\Commands;

use App\Services\Library\ChunkedUploads;
use App\Services\Library\StorageSpace;
use Illuminate\Console\Command;

/** Run every hour by docker/start.sh. */
class TendUploadsCommand extends Command
{
    protected $signature = 'pindo:tend-uploads';

    protected $description = 'Removes video uploads that were never finished and warns the administration when the storage fills up';

    public function handle(ChunkedUploads $uploads, StorageSpace $space): int
    {
        $removed = $uploads->removeAbandoned();
        $space->check();
        $this->line("Removed {$removed} abandoned uploads. Storage used: " . ($space->usedPercent() ?? '?') . '%.');

        return self::SUCCESS;
    }
}
