<?php

namespace App\Services\Admin;

use App\Models\PlatformSetting;
use App\Models\User;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Schema;

/**
 * Settings the super admin can change from the panel without a deploy. Every value has a code
 * default, so the platform behaves exactly as before until someone changes it.
 */
class PlatformSettings
{
    private const CACHE_KEY = 'platform_settings:all';

    /** key => [default, Arabic label, type]. The 'account' ones are changed through PlatformAccount only. */
    public const DEFINITIONS = [
        'commission.live_rate' => [0.15, 'عمولة المنصة على الحصص المباشرة', 'rate'],
        'commission.library_rate' => [0.10, 'عمولة المنصة على المكتبة', 'rate'],
        'commission.course_rate' => [0.20, 'عمولة المنصة على الدورات المباشرة', 'rate'],
        'payouts.dual_approval_threshold' => [50000, 'مبلغ السحب الذي يحتاج موافقة شخصين (دج)', 'amount'],
        'payments.review_eta_hours' => [24, 'مدة مراجعة وصل الدفع التي تُعلَن للتلميذ (ساعات)', 'hours'],
        'payments.account_rip' => ['00799999004147536876', 'رقم RIP', 'account'],
        'payments.account_ccp_key' => ['76', 'مفتاح CCP', 'account'],
        'payments.account_holder' => ['منصة بيندو فيوتشر للتعليم (Pindo Future)', 'باسم', 'account'],
        'recordings.retention_months' => [0, 'مدة بقاء تسجيلات الحصص (أشهر، 0 = لا تُحذف أبدًا)', 'months'],
        'live.not_started_grace_minutes' => [10, 'تنبيه «حصة لم تبدأ» بعد (دقائق)', 'minutes'],
        'live.low_attendance_percent' => [40, 'تنبيه «حضور ضعيف» تحت نسبة (%)', 'percent'],
        'live.low_attendance_after_minutes' => [10, 'فحص الحضور بعد بداية الحصة بـ (دقائق)', 'minutes'],
        'live.servers_near_full_percent' => [80, 'تنبيه «خوادم البث قاربت الامتلاء» عند (%)', 'percent'],
        'live.quality_telemetry' => [0, 'قياس جودة البث عند جميع المشاركين', 'switch'],
        'live.device_recording' => [0, 'تسجيل الحصص على جهاز الأستاذ بدل خادم البث (احتياطي)', 'switch'],
        'security.session_idle_minutes' => [30, 'الخروج التلقائي من لوحة التحكم بعد (دقائق)', 'minutes'],
    ];

    public function get(string $key, mixed $default = null): mixed
    {
        $all = $this->all();
        if (array_key_exists($key, $all)) {
            return $all[$key];
        }

        return $default ?? (self::DEFINITIONS[$key][0] ?? null);
    }

    public function float(string $key): float
    {
        return (float) $this->get($key);
    }

    public function int(string $key): int
    {
        return (int) $this->get($key);
    }

    public function set(string $key, mixed $value, ?User $by = null): void
    {
        $before = $this->get($key);
        PlatformSetting::updateOrCreate(['key' => $key], ['value' => ['v' => $value], 'updated_by' => $by?->id]);
        Cache::forget(self::CACHE_KEY);

        if ($before != $value) {
            app(AuditLogger::class)->log(
                'settings.updated',
                null,
                [$key => $before],
                [$key => $value],
                permission: 'settings.manage',
                actor: $by,
            );
        }
    }

    /** @return array<string, mixed> */
    public function all(): array
    {
        return Cache::remember(self::CACHE_KEY, 300, function () {
            if (! Schema::hasTable('platform_settings')) {
                return [];
            }

            return PlatformSetting::query()->get()
                ->mapWithKeys(fn (PlatformSetting $s) => [$s->key => $s->value['v'] ?? null])
                ->all();
        });
    }
}
