<?php

namespace App\Services\Payments;

use App\Models\AppNotification;
use App\Models\Role;
use App\Models\User;
use App\Services\Admin\AdminActionException;
use App\Services\Admin\PlatformSettings;
use App\Support\PostalAccount;

/** The postal account students pay into. Changed only by the platform owner, from the control center. */
class PlatformAccount
{
    public function __construct(private readonly PlatformSettings $settings) {}

    /** @return array{rip: string, rip_formatted: string, ccp_number: string, ccp_key: string, holder_name: string} */
    public function current(): array
    {
        $rip = (string) $this->settings->get('payments.account_rip');

        return [
            'rip' => $rip,
            'rip_formatted' => PostalAccount::format($rip),
            'ccp_number' => substr($rip, 8, 10),
            'ccp_key' => (string) $this->settings->get('payments.account_ccp_key'),
            'holder_name' => (string) $this->settings->get('payments.account_holder'),
        ];
    }

    public function rip(): string
    {
        return (string) $this->settings->get('payments.account_rip');
    }

    /** The account built into the apps from before it could be changed here. */
    public function isTheOriginal(): bool
    {
        return $this->rip() === PlatformSettings::DEFINITIONS['payments.account_rip'][0];
    }

    public function change(string $rip, string $ccpKey, string $holder, User $actor): void
    {
        if (! $actor->hasAdminPermission('settings.manage')) {
            throw new AdminActionException('تغيير حساب استقبال الدفع صلاحية المدير العام فقط.', 403);
        }
        $account = PostalAccount::parse($rip);
        if (! $account || strlen($account->number) !== 20 || ! $account->keyMatches) {
            throw new AdminActionException('رقم RIP غير صحيح: يوجد رقم ناقص أو خاطئ. انسخه من بريدي موب كما هو.');
        }
        $key = PostalAccount::digits($ccpKey);
        if (strlen($key) !== 2) {
            throw new AdminActionException('مفتاح CCP رقمان.');
        }

        $changed = $account->number !== $this->rip();
        $this->settings->set('payments.account_rip', $account->number, $actor);
        $this->settings->set('payments.account_ccp_key', $key, $actor);
        $this->settings->set('payments.account_holder', trim($holder), $actor);

        // All the money goes there: every owner account hears about it at once.
        if ($changed) {
            User::where('role', Role::ADMIN)->pluck('id')->each(fn (int $id) => AppNotification::create([
                'user_id' => $id,
                'type' => 'payment_account_changed',
                'title' => 'تغيّر حساب استقبال الدفع ⚠️',
                'body' => "غيّر {$actor->name} حساب استقبال الدفع إلى " . PostalAccount::format($account->number) . '. إن لم يكن هذا بعلمك، أعد الحساب الصحيح وغيّر كلمة السر فوراً.',
                'data' => [],
            ]));
        }
    }
}
