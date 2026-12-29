<?php

namespace App\Jobs;

use App\Models\WebPushSubscription;
use App\Services\Push\FcmPushService;
use App\Services\Push\WebPushService;
use Illuminate\Bus\Queueable;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Bus\Dispatchable;
use Illuminate\Queue\InteractsWithQueue;

/**
 * Delivers an already-stored in-app notification to the recipients' phones/browsers.
 * The database row is the source of truth; push is best-effort and never blocks a request.
 */
class SendPushNotificationJob implements ShouldQueue
{
    use Dispatchable, InteractsWithQueue, Queueable;

    private const PEOPLE_PER_JOB = 100;

    public int $tries = 2;
    public int $timeout = 60;

    /**
     * @param  array<int>  $userIds
     */
    public function __construct(
        public array $userIds,
        public string $title,
        public string $body,
        public string $type,
        public array $data = [],
    ) {
        $this->onQueue('high-priority');
    }

    public function handle(FcmPushService $fcm, WebPushService $web): void
    {
        // Android phones, then iPhones and browsers.
        $fcm->sendToUsers($this->userIds, $this->title, $this->body, $this->type, $this->data);
        $web->sendToUsers($this->userIds, $this->title, $this->body, $this->type, $this->data);
    }

    /**
     * Queue a push only when something can receive it, so installs without Firebase pay nothing.
     *
     * @param  array<int>  $userIds
     */
    public static function dispatchIfEnabled(array $userIds, string $title, string $body, string $type, array $data = []): void
    {
        if (empty($userIds)) {
            return;
        }
        if (! app(FcmPushService::class)->isConfigured() && ! WebPushSubscription::whereIn('user_id', $userIds)->exists()) {
            return;
        }

        // Small jobs: one that fails is tried again without disturbing the phones already served,
        // and the two workers share a big class.
        foreach (array_chunk(array_values(array_unique(array_map('intval', $userIds))), self::PEOPLE_PER_JOB) as $people) {
            static::dispatch($people, $title, $body, $type, $data)->afterCommit();
        }
    }
}
