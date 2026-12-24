<?php

namespace App\Services\Admin;

use App\Models\AdminAuditLog;
use App\Models\User;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Arr;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Str;

/**
 * Writes the administrative audit trail: who, with which permission, did what to which record,
 * the values before and after, why, from where. Entries can never be changed afterwards.
 */
class AuditLogger
{
    /** Never stored in the trail, even when they change. */
    private const REDACTED = ['password', 'remember_token', 'two_factor_secret', 'two_factor_recovery_codes', 'api_secret'];

    public function log(
        string $action,
        ?Model $subject = null,
        array $before = [],
        array $after = [],
        ?string $reason = null,
        ?string $permission = null,
        ?User $actor = null,
        ?string $channel = null,
    ): AdminAuditLog {
        $actor ??= Auth::user();
        $request = app()->runningInConsole() ? null : request();

        return AdminAuditLog::create([
            'actor_id' => $actor?->id,
            'actor_name' => $actor?->name,
            'actor_role' => $actor ? ($actor->isSuperAdmin() ? 'super_admin' : $actor->staffRoles->pluck('name')->implode(',')) : 'system',
            'permission' => $permission,
            'action' => $action,
            'subject_type' => $subject ? class_basename($subject) : null,
            'subject_id' => $subject?->getKey(),
            'subject_label' => $subject ? Str::limit($this->labelOf($subject), 250, '') : null,
            'before' => $this->clean($before) ?: null,
            'after' => $this->clean($after) ?: null,
            'reason' => $reason !== null ? trim($reason) : null,
            'ip' => $request?->ip(),
            'user_agent' => $request ? Str::limit((string) $request->userAgent(), 250, '') : null,
            'channel' => $channel ?? $this->guessChannel(),
        ]);
    }

    /**
     * Changed attributes of a model as [before, after], ready for log().
     *
     * @return array{0: array, 1: array}
     */
    public static function diff(array $original, array $changes): array
    {
        $before = [];
        $after = [];
        foreach ($changes as $key => $value) {
            if ($key === 'updated_at') {
                continue;
            }
            $before[$key] = $original[$key] ?? null;
            $after[$key] = $value;
        }

        return [$before, $after];
    }

    private function clean(array $values): array
    {
        $values = Arr::except($values, self::REDACTED);
        foreach ($values as $key => $value) {
            if ($value instanceof \DateTimeInterface) {
                $values[$key] = $value->format(DATE_ATOM);
            }
        }

        return $values;
    }

    private function labelOf(Model $subject): string
    {
        foreach (['name', 'title', 'order_number', 'payout_reference', 'session_id', 'cohort_code', 'recording_code'] as $attribute) {
            if (filled($subject->getAttribute($attribute))) {
                return (string) $subject->getAttribute($attribute);
            }
        }

        return class_basename($subject) . ' #' . $subject->getKey();
    }

    private function guessChannel(): string
    {
        if (app()->runningInConsole()) {
            return 'system';
        }
        $path = request()->path();

        return match (true) {
            str_starts_with($path, 'api/v1/webhooks') => 'webhook',
            str_starts_with($path, 'api/') => 'api',
            default => 'panel',
        };
    }
}
