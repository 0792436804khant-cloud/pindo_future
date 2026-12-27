<?php

namespace App\Filament\Widgets;

use App\Filament\Concerns\AdminFormat;
use App\Filament\Concerns\AdminGate;
use App\Filament\Resources\Cohorts\CohortResource;
use App\Models\ClassroomSession;
use App\Models\ContentReport;
use App\Models\LiveAlert;
use App\Models\Order;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Library\StorageSpace;
use App\Services\Payments\ReceiptQueue;
use Filament\Support\Icons\Heroicon;
use Filament\Widgets\StatsOverviewWidget;
use Filament\Widgets\StatsOverviewWidget\Stat;

/** The numbers that need someone today: what is live, what waits for a decision, money this month. */
class OverviewStats extends StatsOverviewWidget
{
    protected static ?int $sort = 1;

    protected ?string $pollingInterval = '15s';

    protected int | string | array $columnSpan = 'full';

    public static function canView(): bool
    {
        return AdminGate::allows('dashboard.view');
    }

    protected function getStats(): array
    {
        $can = fn (string $p) => AdminGate::allows($p);
        $stats = [];

        if ($can('live.view')) {
            $live = ClassroomSession::where('status', ClassroomSession::STATUS_ACTIVE)->count();
            $alerts = LiveAlert::open()->count();
            $stats[] = Stat::make('حصص مباشرة الآن', $live)
                ->description($alerts > 0 ? "{$alerts} تنبيه مفتوح" : 'لا توجد تنبيهات')
                ->descriptionIcon($alerts > 0 ? Heroicon::OutlinedExclamationTriangle : Heroicon::OutlinedCheckCircle)
                ->color($alerts > 0 ? 'danger' : 'success')
                ->icon(Heroicon::OutlinedSignal)
                ->url(url('/control/live-ops'));
        }
        if ($can('teachers.view')) {
            $pending = User::where('role', 'teacher')->where('verification_status', 'pending')->count();
            $stats[] = Stat::make('أساتذة بانتظار التوثيق', $pending)
                ->description(User::where('role', 'teacher')->where('is_verified', true)->count() . ' أستاذ موثّق')
                ->color($pending > 0 ? 'warning' : 'gray')
                ->icon(Heroicon::OutlinedIdentification)
                ->url(url('/control/teachers'));
        }
        if ($can('cohorts.manage') && ($free = CohortResource::freeWaiting()) > 0) {
            $stats[] = Stat::make('أفواج مجانية تنتظر موافقتك', $free)
                ->color('warning')
                ->icon(Heroicon::OutlinedGift)
                ->url(url('/control/cohorts?tab=free_waiting'));
        }
        if ($can('receipts.view')) {
            ['waiting' => $receipts, 'late' => $late] = app(ReceiptQueue::class)->counts();
            $stats[] = Stat::make('وصولات بانتظار المراجعة', $receipts)
                ->description($late > 0 ? "تجاوزت مهلتها: {$late}" : 'BaridiMob / CCP')
                ->color($late > 0 ? 'danger' : ($receipts > 0 ? 'warning' : 'gray'))
                ->icon(Heroicon::OutlinedReceiptPercent)
                ->url(url('/control/receipts'));
        }
        if ($can('payouts.view')) {
            $payouts = TeacherPayout::whereIn('status', [TeacherPayout::STATUS_REQUESTED, TeacherPayout::STATUS_PROCESSING]);
            $stats[] = Stat::make('طلبات سحب الأساتذة', (clone $payouts)->count())
                ->description(AdminFormat::dzd((clone $payouts)->sum('amount')))
                ->color('info')
                ->icon(Heroicon::OutlinedBanknotes)
                ->url(url('/control/payouts'));
        }
        if ($can('content.moderate')) {
            $reports = ContentReport::open()->count();
            $stats[] = Stat::make('بلاغات مفتوحة', $reports)
                ->color($reports > 0 ? 'danger' : 'gray')
                ->icon(Heroicon::OutlinedFlag)
                ->url(url('/control/reports'));
        }
        if ($can('reports.view') || $can('finance.export')) {
            $month = TeacherEarning::where('created_at', '>=', now()->startOfMonth());
            $stats[] = Stat::make('مداخيل هذا الشهر', AdminFormat::dzd((clone $month)->sum('gross_amount')))
                ->description('عمولة المنصة: ' . AdminFormat::dzd((clone $month)->sum('platform_fee')))
                ->color('success')
                ->icon(Heroicon::OutlinedPresentationChartLine)
                ->chart($this->dailyRevenue());
        }
        if ($can('settings.manage') && ($used = app(StorageSpace::class)->usedPercent()) !== null) {
            $freeGb = app(StorageSpace::class)->freeBytes() / 1073741824;
            $stats[] = Stat::make('مساحة التخزين', "{$used}%")
                ->description('الباقي ' . number_format($freeGb, 1) . ' غيغابايت')
                ->color($used >= config('uploads.warn_percent') ? 'danger' : 'gray')
                ->icon(Heroicon::OutlinedServerStack);
        }
        if ($can('students.view')) {
            $stats[] = Stat::make('التلاميذ', User::where('role', 'student')->count())
                ->description('+' . User::where('role', 'student')->where('created_at', '>=', now()->subDays(7))->count() . ' هذا الأسبوع')
                ->icon(Heroicon::OutlinedAcademicCap);
        }

        return $stats;
    }

    /** @return list<float> */
    private function dailyRevenue(): array
    {
        $rows = TeacherEarning::where('created_at', '>=', now()->subDays(13)->startOfDay())
            ->get(['created_at', 'gross_amount'])
            ->groupBy(fn ($e) => $e->created_at->format('Y-m-d'));
        $out = [];
        for ($i = 13; $i >= 0; $i--) {
            $out[] = (float) ($rows[now()->subDays($i)->format('Y-m-d')] ?? collect())->sum('gross_amount');
        }

        return $out;
    }
}
