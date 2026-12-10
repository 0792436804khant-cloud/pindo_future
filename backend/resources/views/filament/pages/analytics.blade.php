<x-filament-panels::page>
    <style>
        .pf-grid{display:grid;gap:1rem;grid-template-columns:1fr}
        @media(min-width:1200px){.pf-grid{grid-template-columns:1fr 1fr}}
        .pf-table{width:100%;font-size:.875rem;border-collapse:collapse}
        .pf-table th{text-align:start;font-weight:600;padding:.5rem;border-bottom:1px solid rgba(148,163,184,.4)}
        .pf-table td{padding:.45rem .5rem;border-bottom:1px solid rgba(148,163,184,.2)}
        .pf-bar{height:6px;border-radius:3px;background:rgba(148,163,184,.25);overflow:hidden;min-width:60px}
        .pf-bar span{display:block;height:100%;background:#6366f1}
    </style>
    <div class="pf-grid" dir="rtl">
        <x-filament::section heading="الأساتذة الأكثر تلاميذ">
            <table class="pf-table">
                <thead><tr><th>الأستاذ</th><th>الولاية</th><th>الأفواج</th><th>التلاميذ</th><th>حصص 30 يوماً</th>@if ($showMoney)<th>الصافي (دج)</th>@endif</tr></thead>
                <tbody>
                @forelse ($teachers as $t)
                    <tr><td>{{ $t['teacher'] }}</td><td>{{ $wilaya($t['wilaya']) }}</td><td>{{ $t['cohorts'] }}</td><td><b>{{ $t['students'] }}</b></td><td>{{ $t['sessions_30d'] }}</td>@if ($showMoney)<td>{{ number_format($t['net_earnings']) }}</td>@endif</tr>
                @empty
                    <tr><td colspan="6">لا توجد بيانات بعد</td></tr>
                @endforelse
                </tbody>
            </table>
        </x-filament::section>
        <x-filament::section heading="امتلاء الأفواج النشطة">
            <table class="pf-table">
                <thead><tr><th>الفوج</th><th>الأستاذ</th><th>المسجلون</th><th>الامتلاء</th></tr></thead>
                <tbody>
                @forelse ($cohorts as $c)
                    <tr>
                        <td>{{ $c['cohort'] }}</td><td>{{ $c['teacher'] }}</td>
                        <td>{{ $c['enrolled'] }}{{ $c['capacity'] ? ' / ' . $c['capacity'] : '' }}</td>
                        <td>@if ($c['fill'] !== null)<div class="pf-bar"><span style="width:{{ min(100, $c['fill']) }}%"></span></div>{{ $c['fill'] }}%@else — @endif</td>
                    </tr>
                @empty
                    <tr><td colspan="4">لا توجد أفواج نشطة</td></tr>
                @endforelse
                </tbody>
            </table>
        </x-filament::section>
    </div>
</x-filament-panels::page>
