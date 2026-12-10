<?php

namespace App\Services\Admin;

use RuntimeException;

/** An administrative action that cannot be done (shown to the staff member as is, in Arabic). */
class AdminActionException extends RuntimeException
{
    public function __construct(string $message, public readonly int $status = 422)
    {
        parent::__construct($message);
    }
}
