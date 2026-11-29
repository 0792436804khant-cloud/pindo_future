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

        return Command::SUCCESS;
    }
}
