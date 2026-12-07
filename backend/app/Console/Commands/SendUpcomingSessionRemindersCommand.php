<?php

namespace App\Console\Commands;

use App\Services\NotificationService;
use Illuminate\Console\Command;

class SendUpcomingSessionRemindersCommand extends Command
{
    protected $signature = 'pindo:send-session-reminders';

    protected $description = 'Dispatch deduplicated pre-session reminders (24h & 1h before start) to teachers, students, and parents';

    public function handle(NotificationService $notificationService): int
    {
        $count = $notificationService->dispatchUpcomingSessionReminders();
        $this->info("Dispatched {$count} upcoming session reminder notifications.");

        // Same 60-second loop also clears notices of sessions that are over, cancelled or deleted.
        $retired = $notificationService->pruneObsoleteSessionNotifications();
        if ($retired > 0) {
            $this->info("Retired {$retired} obsolete session notifications.");
        }

        return Command::SUCCESS;
    }
}
