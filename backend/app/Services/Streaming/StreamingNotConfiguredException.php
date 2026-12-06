<?php

namespace App\Services\Streaming;

use RuntimeException;

/**
 * Raised when LiveKit credentials are missing or too weak to sign access tokens.
 */
class StreamingNotConfiguredException extends RuntimeException
{
}
