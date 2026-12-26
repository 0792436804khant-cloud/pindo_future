<?php

namespace App\Mail;

use Illuminate\Support\Facades\Http;
use Symfony\Component\Mailer\SentMessage;
use Symfony\Component\Mailer\Transport\AbstractTransport;
use Symfony\Component\Mime\Address;
use Symfony\Component\Mime\MessageConverter;

/** Sends mail through https://resend.com with one HTTPS request (no SMTP, no extra package). */
class ResendTransport extends AbstractTransport
{
    public function __construct(private readonly string $key)
    {
        parent::__construct();
    }

    protected function doSend(SentMessage $message): void
    {
        $email = MessageConverter::toEmail($message->getOriginalMessage());

        Http::withToken($this->key)->acceptJson()->timeout(15)
            ->post('https://api.resend.com/emails', array_filter([
                'from' => $email->getFrom()[0]->toString(),
                'to' => array_map(fn (Address $to) => $to->getAddress(), $email->getTo()),
                'subject' => $email->getSubject(),
                'html' => $email->getHtmlBody(),
                'text' => $email->getTextBody(),
            ]))
            ->throw();
    }

    public function __toString(): string
    {
        return 'resend';
    }
}
