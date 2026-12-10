<x-filament-panels::page>
    <link rel="stylesheet" href="{{ asset('control-assets/vendor/leaflet-1.9.4/leaflet.css') }}">
    <style>
        .pf-map-wrap{display:grid;gap:1rem;grid-template-columns:1fr}
        @media(min-width:1200px){.pf-map-wrap{grid-template-columns:3fr 1fr}}
        #pf-map{height:72vh;min-height:480px;border-radius:.75rem;background:#e5edf5}
        .pf-card{border-radius:.75rem;padding:1rem;background:rgba(148,163,184,.12)}
        .pf-card h3{font-weight:700;margin-bottom:.5rem}
        .pf-legend span{display:inline-block;width:14px;height:14px;border-radius:3px;margin-inline-end:.35rem;vertical-align:middle}
        .pf-tabs button{padding:.35rem .75rem;border-radius:.5rem;background:rgba(148,163,184,.18);margin-inline-end:.35rem}
        .pf-tabs button.on{background:#4f46e5;color:#fff}
        .pf-list{max-height:40vh;overflow:auto;font-size:.875rem}
        .pf-list div{display:flex;justify-content:space-between;padding:.2rem 0;border-bottom:1px solid rgba(148,163,184,.25)}
    </style>

    <div class="pf-tabs" dir="rtl">
        <button type="button" data-metric="teachers" class="on">الأساتذة الموثّقون</button>
        <button type="button" data-metric="students">التلاميذ</button>
        <label style="margin-inline-start:1rem;font-size:.875rem"><input type="checkbox" id="pf-points" checked> نقاط البلديات</label>
    </div>

    <div class="pf-map-wrap" dir="rtl">
        <div id="pf-map" wire:ignore></div>
        <div style="display:flex;flex-direction:column;gap:1rem">
            <div class="pf-card">
                <h3>ملخص</h3>
                <div>الأساتذة الموثّقون: <b>{{ $summary['teachers'] }}</b></div>
                <div>التلاميذ: <b>{{ $summary['students'] }}</b></div>
                <div style="font-size:.8rem;color:#64748b;margin-top:.35rem">
                    الولايات التي فيها أقل من {{ $mapData['kMin'] }} تلاميذ لا تظهر منفردة لحماية الخصوصية
                    (مجموعها: {{ $summary['otherStudents'] }} تلميذ في «ولايات أخرى»).
                </div>
                @if ($summary['withoutCommune'] > 0)
                    <div style="font-size:.8rem;color:#b45309;margin-top:.35rem">{{ $summary['withoutCommune'] }} أستاذ موثّق بلا بلدية محددة (لا يظهر كنقطة).</div>
                @endif
            </div>
            <div class="pf-card pf-legend" id="pf-legend"></div>
            <div class="pf-card"><h3 id="pf-rank-title">الترتيب</h3><div class="pf-list" id="pf-rank"></div></div>
        </div>
    </div>

    <script src="{{ asset('control-assets/vendor/leaflet-1.9.4/leaflet.js') }}"></script>
    <script type="application/json" id="pf-map-data">@json($mapData)</script>
    <script src="{{ asset('control-assets/teacher-map.js') }}?v=1"></script>
</x-filament-panels::page>
