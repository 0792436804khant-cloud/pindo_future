<?php

namespace App\Mail;

use App\Services\Auth\PasswordResetService;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldBeEncrypted;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Mail\Mailable;
use Illuminate\Mail\Mailables\Content;
use Illuminate\Mail\Mailables\Envelope;

/** The 6-digit code. Queued and encrypted, so the code is never readable in the queue. */
class PasswordResetCode extends Mailable implements ShouldBeEncrypted, ShouldQueue
{
    use Queueable;

    public function __construct(public string $name, public string $code)
    {
        $this->onQueue('high-priority');
    }

    public function envelope(): Envelope
    {
        return new Envelope(subject: 'رمز استرجاع كلمة السر - Pindo Future');
    }

    public function content(): Content
    {
        return new Content(
            view: 'mail.password-reset-code',
            text: 'mail.password-reset-code-text',
            with: ['minutes' => PasswordResetService::MINUTES],
        );
    }
}
