<?php

namespace App\Console\Commands;

use App\Services\Payments\ReceiptQueue;
use Illuminate\Console\Command;

class AlertLateReceiptsCommand extends Command
{
    protected $signature = 'pindo:alert-late-receipts';

    protected $description = 'Tell the reviewers about payment receipts close to the time promised to the student.';

    public function handle(ReceiptQueue $queue): int
    {
        $this->info("Receipts close to their deadline: {$queue->alertReviewers()}");

        return self::SUCCESS;
    }
}
