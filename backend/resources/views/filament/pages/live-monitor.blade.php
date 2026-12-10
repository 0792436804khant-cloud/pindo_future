<x-filament-panels::page>
    <style>.pf-chip{border-radius:.4rem;padding:.25rem .55rem;background:rgba(148,163,184,.18)}</style>
    <div dir="rtl" style="display:flex;flex-direction:column;gap:1rem">
        <div style="display:flex;flex-wrap:wrap;align-items:center;gap:.6rem;font-size:.875rem">
            <span class="pf-chip">الأستاذ: {{ $classroom?->teacher?->name }}</span>
            @if ($classroom?->cohort)
                <span class="pf-chip">الفوج: {{ $classroom->cohort->name }}</span>
            @endif
            <span class="pf-chip" style="background:#fef3c7;color:#92400e">وضع مخفي: لا يراك المشاركون ولا تنشر صوتاً أو صورة</span>
            <span id="lk-status" class="pf-chip">...</span>
            <button type="button" id="lk-audio" class="pf-chip" style="background:#4f46e5;color:#fff;cursor:pointer;border:0">تشغيل الصوت</button>
        </div>

        @if ($error)
            <div style="border:1px solid #fda4af;background:#fff1f2;color:#be123c;border-radius:.6rem;padding:1rem">{{ $error }}</div>
        @else
            <div id="lk-grid" style="display:grid;gap:.75rem;grid-template-columns:repeat(auto-fill,minmax(320px,1fr))"></div>
            <p id="lk-empty" style="font-size:.875rem;color:#6b7280">بانتظار الفيديو...</p>

            <script src="{{ asset('control-assets/vendor/livekit-client-2.26.3.umd.js') }}"></script>
            <script type="application/json" id="lk-conn">@json($connection)</script>
            <script src="{{ asset('control-assets/live-monitor.js') }}?v=1"></script>
        @endif
    </div>
</x-filament-panels::page>
