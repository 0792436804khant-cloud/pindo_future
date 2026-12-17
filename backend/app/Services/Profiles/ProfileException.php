<?php

namespace App\Services\Profiles;

use Illuminate\Http\JsonResponse;
use RuntimeException;

/** A refused showcase action, answered as JSON with an Arabic message. */
class ProfileException extends RuntimeException
{
    public function __construct(string $message, public readonly int $status = 422)
    {
        parent::__construct($message);
    }

    public function render(): JsonResponse
    {
        return response()->json(['status' => 'error', 'message' => $this->getMessage()], $this->status);
    }
}
