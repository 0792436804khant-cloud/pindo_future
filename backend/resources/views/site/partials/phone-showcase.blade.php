{{-- Phone mockup that plays real screenshots of the app. --}}
@php
    $shots = [
        ['file' => 'groups', 'key' => 'shot_groups', 'label' => 'الأفواج', 'alt' => 'شاشة إدارة الأفواج الدراسية في تطبيق Pindo Future'],
        ['file' => 'schedule', 'key' => 'shot_schedule', 'label' => 'جدول الحصص', 'alt' => 'شاشة الجدول والرزنامة الدراسية في تطبيق Pindo Future'],
        ['file' => 'teacher-profile', 'key' => 'shot_profile', 'label' => 'ملف الأستاذ', 'alt' => 'شاشة حساب الأستاذ في تطبيق Pindo Future'],
    ];
@endphp
<style>
    .phone-stage { perspective: 1400px; }
    .phone-tilt { transition: transform .35s ease-out; transform-style: preserve-3d; }
    .phone {
        position: relative;
        width: min(286px, 78vw);
        margin-inline: auto;
        padding: 9px;
        border-radius: 48px;
        background: linear-gradient(150deg, #475569, #0F172A 30%, #020617 70%, #334155);
        box-shadow: 0 0 0 1px rgba(255, 255, 255, .14), 0 40px 80px -24px rgba(0, 0, 0, .85), 0 0 70px -10px rgba(34, 211, 238, .28);
    }
    .phone::before, .phone::after {
        content: '';
        position: absolute;
        right: -3px;
        width: 3px;
        border-radius: 0 3px 3px 0;
        background: #475569;
    }
    .phone::before { top: 118px; height: 46px; }
    .phone::after { top: 182px; height: 76px; }
    .phone__screen {
        position: relative;
        overflow: hidden;
        border-radius: 39px;
        background: #0F172A;
        direction: ltr;
    }
    .phone__bar {
        position: relative;
        z-index: 3;
        display: flex;
        align-items: center;
        justify-content: space-between;
        height: 32px;
        padding: 0 22px;
        background: #11162A;
        color: #E2E8F0;
        font: 700 11px/1 'Plus Jakarta Sans', sans-serif;
    }
    .phone__camera {
        position: absolute;
        left: 50%;
        top: 9px;
        width: 13px;
        height: 13px;
        margin-left: -6px;
        border-radius: 50%;
        background: radial-gradient(circle at 35% 35%, #1E3A5F, #000 60%);
    }
    .phone__view { position: relative; aspect-ratio: 640 / 1317; background: #050814; }
    .phone__shot {
        position: absolute;
        inset: 0;
        width: 100%;
        height: 100%;
        opacity: 0;
        transform: translateX(14%) scale(.97);
        transition: opacity .55s ease, transform .7s cubic-bezier(.2, .8, .2, 1);
    }
    .phone__shot.is-active { opacity: 1; transform: none; }
    .phone__splash {
        --logo-size: 116px;
        position: absolute;
        inset: 0;
        z-index: 2;
        display: none;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 26px;
        background: radial-gradient(circle at 50% 42%, #17204A, #050814 68%);
        transition: opacity .6s ease, transform .6s ease;
    }
    .phone__splash.is-on { display: flex; }
    .phone__splash.is-leaving { opacity: 0; transform: scale(1.12); }
    .shot-tab {
        position: relative;
        overflow: hidden;
        display: inline-flex;
        align-items: center;
        min-height: 44px;
        padding: 0 clamp(10px, 3.2vw, 16px);
        border-radius: 14px;
        border: 1px solid rgba(255, 255, 255, .1);
        background: rgba(15, 23, 42, .8);
        color: #CBD5E1;
        font-size: 12px;
        font-weight: 800;
        white-space: nowrap;
        transition: color .2s, border-color .2s, background-color .2s;
    }
    .shot-tab:hover { color: #fff; border-color: rgba(34, 211, 238, .4); }
    .shot-tab:focus-visible { outline: 2px solid #22D3EE; outline-offset: 2px; }
    .shot-tab[aria-pressed="true"] { color: #fff; border-color: rgba(34, 211, 238, .55); background: rgba(34, 211, 238, .13); }
    .shot-tab::after {
        content: '';
        position: absolute;
        inset-inline: 0;
        bottom: 0;
        height: 3px;
        background: linear-gradient(90deg, #22D3EE, #A78BFA);
        transform: scaleX(0);
        transform-origin: left;
    }
    [dir="rtl"] .shot-tab::after { transform-origin: right; }
    .is-playing .shot-tab[aria-pressed="true"]::after { animation: shotProgress var(--shot-time, 4000ms) linear forwards; }
    @keyframes shotProgress { to { transform: scaleX(1); } }
    @media (prefers-reduced-motion: reduce) {
        .phone-tilt, .phone__shot { transition: none; }
        .float-slow { animation: none; }
    }
</style>

<div id="phone-showcase" class="phone-stage">
    <div class="relative float-slow">
        <div class="absolute -inset-4 bg-gradient-to-tr from-violet-600/30 via-cyan-500/20 to-emerald-500/20 rounded-[60px] blur-2xl"></div>
        <div class="phone-tilt">
            <div class="phone">
                <div class="phone__screen">
                    <div class="phone__bar" aria-hidden="true">
                        <span>9:41</span>
                        <span class="phone__camera"></span>
                        <svg width="34" height="11" viewBox="0 0 34 11" fill="currentColor"><rect x="0" y="7" width="2.5" height="4" rx="1"/><rect x="4" y="4.5" width="2.5" height="6.5" rx="1"/><rect x="8" y="2" width="2.5" height="9" rx="1"/><rect x="15.5" y="1.5" width="15" height="8.5" rx="2.5" fill="none" stroke="currentColor"/><rect x="17.2" y="3.2" width="9.5" height="5.1" rx="1.2"/><rect x="31.5" y="4" width="1.6" height="3.5" rx=".8"/></svg>
                    </div>
                    <div class="phone__view">
                        @foreach ($shots as $i => $shot)
                            <img class="phone__shot {{ $i === 0 ? 'is-active' : '' }}" src="/images/app/{{ $shot['file'] }}.webp" alt="{{ $shot['alt'] }}" width="640" height="1317" @if ($i > 0) aria-hidden="true" @endif>
                        @endforeach
                        <div class="phone__splash" aria-hidden="true">
                            @include('site.partials.logo-motion')
                            <span class="text-white text-lg font-black tracking-tight">Pindo <span class="text-cyan-400">Future</span></span>
                        </div>
                    </div>
                </div>
            </div>
        </div>
    </div>

    <div class="relative flex flex-wrap items-center justify-center gap-2 mt-8">
        @foreach ($shots as $i => $shot)
            <button type="button" class="shot-tab" aria-pressed="{{ $i === 0 ? 'true' : 'false' }}">
                <span data-i18n="{{ $shot['key'] }}">{{ $shot['label'] }}</span>
            </button>
        @endforeach
    </div>
</div>

<script>
    (() => {
        const root = document.getElementById('phone-showcase');
        const shots = [...root.querySelectorAll('.phone__shot')];
        const tabs = [...root.querySelectorAll('.shot-tab')];
        const splash = root.querySelector('.phone__splash');
        const tilt = root.querySelector('.phone-tilt');
        const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
        const SHOT_TIME = 4000;
        const SPLASH_TIME = 2200;
        root.style.setProperty('--shot-time', SHOT_TIME + 'ms');

        let current = 0;
        let timer = null;
        let intro = !calm;
        let chosen = calm;   // the visitor picked a screen: stay on it
        let hovered = false;
        let visible = false;

        function show(index) {
            current = (index + shots.length) % shots.length;
            shots.forEach((shot, i) => {
                shot.classList.toggle('is-active', i === current);
                shot.removeAttribute('aria-hidden');
                if (i !== current) shot.setAttribute('aria-hidden', 'true');
            });
            tabs.forEach((tab, i) => tab.setAttribute('aria-pressed', String(i === current)));
        }

        function schedule() {
            clearTimeout(timer);
            const playing = !intro && !chosen && !hovered && visible && !document.hidden;
            root.classList.toggle('is-playing', playing);
            if (playing) timer = setTimeout(() => { show(current + 1); schedule(); }, SHOT_TIME);
        }

        function choose(index) {
            chosen = true;
            endIntro();
            show(index);
        }

        function endIntro() {
            if (intro) {
                intro = false;
                splash.classList.add('is-leaving');
                setTimeout(() => splash.classList.remove('is-on'), 600);
            }
            schedule();
        }

        tabs.forEach((tab, i) => tab.addEventListener('click', () => choose(i)));

        let touchX = null;
        const phone = root.querySelector('.phone');
        phone.addEventListener('touchstart', e => { touchX = e.changedTouches[0].clientX; }, { passive: true });
        phone.addEventListener('touchend', e => {
            if (touchX === null) return;
            const moved = e.changedTouches[0].clientX - touchX;
            touchX = null;
            if (Math.abs(moved) > 40) choose(current + (moved < 0 ? 1 : -1));
        }, { passive: true });

        if (matchMedia('(hover: hover)').matches) {
            root.addEventListener('pointerenter', () => { hovered = true; schedule(); });
            root.addEventListener('pointerleave', () => { hovered = false; tilt.style.transform = ''; schedule(); });
            if (!calm) root.addEventListener('pointermove', e => {
                const box = root.getBoundingClientRect();
                const x = (e.clientX - box.left) / box.width - .5;
                const y = (e.clientY - box.top) / box.height - .5;
                tilt.style.transform = `rotateY(${x * 14}deg) rotateX(${-y * 10}deg)`;
            });
        }

        document.addEventListener('visibilitychange', schedule);

        if (intro) splash.classList.add('is-on');
        let introStarted = false;
        new IntersectionObserver(entries => {
            visible = entries[entries.length - 1].isIntersecting;
            // The opening logo plays when the phone is first seen, not before.
            if (visible && intro && !introStarted) {
                introStarted = true;
                setTimeout(endIntro, SPLASH_TIME);
            }
            schedule();
        }, { threshold: .35 }).observe(phone);
    })();
</script>
