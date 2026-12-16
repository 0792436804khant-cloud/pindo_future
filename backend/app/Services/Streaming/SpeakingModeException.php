<?php

namespace App\Services\Streaming;

use RuntimeException;

/** A speaking-mode request the server refuses, with an Arabic message for the teacher's app. */
class SpeakingModeException extends RuntimeException
{
    public const DISABLED = 'speaking_disabled';
    public const SESSION_ENDED = 'session_ended';
    public const NOT_PARTICIPANT = 'not_participant';
    public const LIMIT_REACHED = 'limit_reached';
    public const TOO_MANY_STUDENTS = 'too_many_students';
    public const LIVEKIT_FAILED = 'livekit_failed';

    public function __construct(
        public readonly string $reason,
        string $message,
        public readonly int $status = 409,
    ) {
        parent::__construct($message);
    }
}
