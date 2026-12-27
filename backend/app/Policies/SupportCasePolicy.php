<?php

namespace App\Policies;

use App\Models\SupportCase;
use App\Models\User;

/** In the app a conversation belongs to whoever opened it; the staff answers from the control center. */
class SupportCasePolicy
{
    public function participate(User $user, SupportCase $case): bool
    {
        return $case->user_id === $user->id;
    }
}
