<?php

namespace App\Policies;

use App\Models\ContentReport;
use App\Models\User;

/** The reporter follows the report in the app; the staff handles it in the control center. */
class ContentReportPolicy
{
    public function participate(User $user, ContentReport $report): bool
    {
        return $report->reporter_id === $user->id;
    }
}
