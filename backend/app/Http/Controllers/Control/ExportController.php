<?php

namespace App\Http\Controllers\Control;

use App\Http\Controllers\Controller;
use App\Models\AdminAuditLog;
use App\Models\Order;
use App\Models\TeacherEarning;
use App\Models\TeacherPayout;
use App\Models\User;
use App\Services\Admin\AuditLogger;
use App\Services\Admin\GeoStatsService;
use App\Services\Admin\PayoutReviewService;
use App\Services\Admin\ReportsService;
use App\Services\BilingualTaxonomyService;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\StreamedResponse;

/**
 * CSV exports of the control center (UTF-8 with BOM so Excel shows Arabic correctly). Each export
 * needs its own permission and is written to the audit log. Student data is exported only as
 * aggregates (k-anonymity), never as a list of people.
 */
class ExportController extends Controller
{
    private const PERMISSIONS = [
        'orders' => 'finance.export',
        'payouts' => 'finance.export',
        'earnings' => 'finance.export',
        'revenue' => 'finance.export',
        'audit' => 'audit.view',
        'teachers' => 'reports.export',
        'wilayas' => 'reports.export',
        'cohorts' => 'reports.export',
        'registrations' => 'reports.export',
    ];

    public function __invoke(Request $request, string $type): StreamedResponse|RedirectResponse
    {
        $user = $request->user();
        if (! $user) {
            return redirect('/control/login');
        }
        $permission = self::PERMISSIONS[$type] ?? null;
        abort_if($permission === null, 404);
        abort_unless($user instanceof User && $user->canAccessAdmin() && $user->hasAdminPermission($permission), 403);

        $from = $request->date('from') ?? now()->subDays(90)->startOfDay();
        $until = ($request->date('until') ?? now())->endOfDay();
        [$headers, $rows] = $this->dataset($type, $from, $until, $user);

        app(AuditLogger::class)->log('export.' . $type, null, after: [
            'rows' => count($rows),
            'from' => $from->toDateString(),
            'until' => $until->toDateString(),
        ], permission: $permission, actor: $user);

        $filename = "pindo-{$type}-" . now()->format('Ymd-His') . '.csv';

        return response()->streamDownload(function () use ($headers, $rows) {
            $out = fopen('php://output', 'w');
            fwrite($out, "\xEF\xBB\xBF");
            fputcsv($out, $headers);
            foreach ($rows as $row) {
                fputcsv($out, array_map(self::cell(...), $row));
            }
            fclose($out);
        }, $filename, ['Content-Type' => 'text/csv; charset=UTF-8', 'Cache-Control' => 'no-store']);
    }

    /** Names and references typed by users must never run as a spreadsheet formula. */
    private static function cell(mixed $value): mixed
    {
        $value = is_array($value) ? implode(' | ', $value) : $value;

        return is_string($value) && ! is_numeric($value) && preg_match('/^[\s]*[=+\-@]|^[\t\r]/u', $value) ? "'" . $value : $value;
    }

    /** @return array{0: list<string>, 1: list<array>} */
    private function dataset(string $type, $from, $until, User $user): array
    {
        $wilaya = fn ($code) => $code ? (BilingualTaxonomyService::WILAYAS[$code][1] ?? $code) : '';
        $reports = app(ReportsService::class);

        return match ($type) {
            'orders' => [
                ['الطلب', 'رقم العملية', 'التلميذ', 'الفوج', 'الأستاذ', 'المدرسة أو الأكاديمية', 'المبلغ (دج)', 'الحالة', 'طريقة الدفع', 'التاريخ', 'تاريخ الدفع'],
                Order::with(['user:id,name', 'cohort.teacher:id,name', 'cohort.institution:id,name', 'course.teacher:id,name', 'course.institution:id,name'])->whereBetween('created_at', [$from, $until])->orderBy('id')->get()
                    ->map(fn (Order $o) => [$o->order_number, $o->tx_reference, $o->user?->name, $o->cohort?->name ?? $o->course?->title, $o->taughtBy()?->name, $o->institution()?->name, (float) $o->amount, $o->status, $o->payment_method, $o->created_at?->format('Y-m-d H:i'), $o->paid_at?->format('Y-m-d H:i')])->all(),
            ],
            'payouts' => [
                ['المرجع', 'الأستاذ', 'المبلغ (دج)', 'الطريقة', 'الحساب', 'الحالة', 'تاريخ الطلب', 'تاريخ المعالجة'],
                TeacherPayout::with('teacher:id,name')->whereBetween('created_at', [$from, $until])->orderBy('id')->get()
                    ->map(fn (TeacherPayout $p) => [$p->payout_reference, $p->teacher?->name, (float) $p->amount, $p->payout_method,
                        $user->hasAdminPermission('payouts.approve') ? ($p->ccp_account ?: $p->bank_account_rib ?: $p->destination_account) : PayoutReviewService::maskAccount($p->ccp_account ?: $p->bank_account_rib ?: $p->destination_account),
                        $p->status, $p->created_at?->format('Y-m-d H:i'), $p->processed_at?->format('Y-m-d H:i')])->all(),
            ],
            'earnings' => [
                ['الأستاذ', 'الطلب', 'الباقة', 'الإجمالي (دج)', 'عمولة المنصة (دج)', 'صافي الأستاذ (دج)', 'الحالة', 'التاريخ'],
                TeacherEarning::with(['teacher:id,name', 'order:id,order_number'])->whereBetween('created_at', [$from, $until])->orderBy('id')->get()
                    ->map(fn (TeacherEarning $e) => [$e->teacher?->name, $e->order?->order_number, $e->package_type, (float) $e->gross_amount, (float) $e->platform_fee, (float) $e->net_amount, $e->status, $e->created_at?->format('Y-m-d')])->all(),
            ],
            'revenue' => [
                ['الشهر', 'الإجمالي (دج)', 'عمولة المنصة (دج)', 'صافي الأساتذة (دج)', 'عدد الاشتراكات'],
                array_map(fn ($r) => array_values($r), array_map(fn ($r) => [$r['month'], $r['gross'], $r['platform_fee'], $r['teacher_net'], $r['orders']], $reports->monthlyRevenue(24))),
            ],
            'registrations' => [
                ['الشهر', 'تلاميذ', 'أساتذة', 'أولياء'],
                array_map(fn ($r) => array_values($r), $reports->monthlyRegistrations(24)),
            ],
            'audit' => [
                ['الوقت', 'المنفّذ', 'الدور', 'الإجراء', 'الصلاحية', 'النوع', 'المعرّف', 'على', 'السبب', 'IP', 'القناة'],
                AdminAuditLog::whereBetween('created_at', [$from, $until])->orderBy('id')->get()
                    ->map(fn (AdminAuditLog $l) => [$l->created_at?->format('Y-m-d H:i:s'), $l->actor_name, $l->actor_role, $l->action, $l->permission, $l->subject_type, $l->subject_id, $l->subject_label, $l->reason, $l->ip, $l->channel])->all(),
            ],
            'teachers' => [
                ['الأستاذ', 'الولاية', 'الأفواج', 'التلاميذ النشطون', 'حصص آخر 30 يوماً', 'صافي الأرباح (دج)'],
                array_map(fn ($r) => [$r['teacher'], $wilaya($r['wilaya']), $r['cohorts'], $r['students'], $r['sessions_30d'], $r['net_earnings']], $reports->topTeachers(1000)),
            ],
            'wilayas' => $this->wilayaRows($user),
            'cohorts' => [
                ['الفوج', 'الأستاذ', 'المادة', 'المسجلون', 'السعة', 'نسبة الامتلاء %'],
                array_map(fn ($r) => array_values($r), $reports->cohortFill()),
            ],
        };
    }

    private function wilayaRows(User $user): array
    {
        $geo = app(GeoStatsService::class);
        $teachers = $geo->teachersByWilaya($user);
        $students = $geo->studentsByWilaya($user);
        $rows = [];
        foreach (BilingualTaxonomyService::WILAYAS as $code => [, $ar]) {
            $rows[] = [
                sprintf('%02d', $code),
                $ar,
                $teachers[$code] ?? 0,
                in_array($code, $students['hidden'], true) ? 'أقل من ' . GeoStatsService::K_MIN : ($students['by_wilaya'][$code] ?? 0),
            ];
        }
        $rows[] = ['—', 'ولايات أخرى (مدمجة للخصوصية)', '', $students['other']];

        return [['الرمز', 'الولاية', 'الأساتذة الموثّقون', 'التلاميذ'], $rows];
    }
}
