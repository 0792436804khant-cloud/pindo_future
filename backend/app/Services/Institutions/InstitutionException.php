<?php

namespace App\Services\Institutions;

use Illuminate\Http\JsonResponse;
use RuntimeException;

/** A refused institution action, with the Arabic message shown to the user. */
class InstitutionException extends RuntimeException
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
