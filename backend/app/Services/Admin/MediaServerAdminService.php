<?php

namespace App\Services\Admin;

use App\Models\LiveAlert;
use App\Models\MediaServer;
use App\Models\User;
use App\Services\Streaming\MediaServerHealth;

/** The super admin adds, changes, pauses and tests media servers. */
class MediaServerAdminService
{
    public function __construct(
        private readonly MediaServerHealth $health,
        private readonly AuditLogger $audit,
    ) {}

    public function create(array $data, User $actor): MediaServer
    {
        $server = MediaServer::create($this->clean($data));
        $this->audit->log('media_server.created', $server, after: $this->visible($server), permission: 'settings.manage', actor: $actor);

        return $this->health->check($server->refresh());
    }

    public function update(MediaServer $server, array $data, User $actor): MediaServer
    {
        $server->fill($this->clean($data));
        // The classes on it hold tokens for this address, signed with this key.
        if ($server->isDirty(['url', 'api_key', 'api_secret']) && $server->runningSessions()->exists()) {
            throw new AdminActionException('توجد حصص على هذا الخادم الآن. غيّر عنوانه أو مفاتيحه بعد انتهائها.');
        }

        $before = $server->getOriginal();
        $secretChanged = $server->isDirty('api_secret');
        $server->save();
        [$old, $new] = AuditLogger::diff($before, $server->getChanges());
        if ($new !== []) {
            $this->audit->log('media_server.updated', $server, $old, $new + ($secretChanged ? ['secret_changed' => true] : []),
                permission: 'settings.manage', actor: $actor);
        }
        if (! $server->is_enabled) {
            LiveAlert::open()->where('dedupe_key', LiveAlert::SERVER_DOWN . ":{$server->id}")->update(['resolved_at' => now(), 'resolved_by' => $actor->id]);
        }

        return $this->health->check($server);
    }

    /** Pausing sends no new class to the server; the running ones finish on it. */
    public function setEnabled(MediaServer $server, bool $enabled, User $actor): MediaServer
    {
        return $this->update($server, ['is_enabled' => $enabled], $actor);
    }

    public function test(MediaServer $server): MediaServer
    {
        $server = $this->health->check($server);
        if ($server->isFailing()) {
            throw new AdminActionException("الخادم لا يجيب: {$server->last_error}");
        }

        return $server;
    }

    private function clean(array $data): array
    {
        if (isset($data['url'])) {
            $data['url'] = rtrim(trim((string) $data['url']), '/');
        }
        if (blank($data['api_secret'] ?? null)) {
            unset($data['api_secret']); // The form never shows it: empty means unchanged.
        }

        return $data;
    }

    private function visible(MediaServer $server): array
    {
        return $server->only(['name', 'url', 'capacity', 'is_enabled', 'supports_recording']);
    }
}
