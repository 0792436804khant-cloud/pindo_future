{{-- Animated Pindo Future logo. Size comes from --logo-size on the element or a parent. --}}
@once
    <style>
        .logo-motion {
            position: relative;
            display: inline-block;
            width: var(--logo-size, 132px);
            height: var(--logo-size, 132px);
            animation: logoEnter 1s cubic-bezier(.2, .9, .25, 1.15) both;
        }
        .logo-motion > * { position: absolute; }
        .logo-motion__halo {
            inset: -16%;
            border-radius: 50%;
            background: conic-gradient(from 0deg, #22D3EE, #7C3AED, #10B981, #22D3EE);
            filter: blur(calc(var(--logo-size, 132px) * .16));
            opacity: .5;
            animation: logoSpin 9s linear infinite, logoBreathe 4s ease-in-out infinite;
        }
        .logo-motion__mark { inset: 0; width: 100%; height: 100%; }
        /* A light running along the logo's own ring. */
        .logo-motion__ring {
            inset: 0;
            border-radius: 50%;
            background: conic-gradient(from 0deg, transparent 0 62%, rgba(34, 211, 238, .9) 82%, #FFFFFF 92%, transparent 94%);
            -webkit-mask: radial-gradient(closest-side, transparent 90.5%, #000 91.5% 99%, transparent 100%);
            mask: radial-gradient(closest-side, transparent 90.5%, #000 91.5% 99%, transparent 100%);
            animation: logoSpin 3.6s linear infinite;
        }
        .logo-motion__shine {
            inset: 5%;
            border-radius: 50%;
            overflow: hidden;
        }
        .logo-motion__shine::after {
            content: '';
            position: absolute;
            inset: -20% 0;
            background: linear-gradient(105deg, transparent 40%, rgba(255, 255, 255, .34) 50%, transparent 60%);
            transform: translateX(-100%);
            animation: logoShine 5s ease-in-out 1.2s infinite;
        }
        /* Sits exactly on the star drawn in the logo. */
        .logo-motion__star {
            left: 73%;
            top: 25.2%;
            width: 30%;
            height: 30%;
            margin: -15% 0 0 -15%;
            filter: drop-shadow(0 0 5px #67E8F9);
            animation: logoTwinkle 2.8s ease-in-out infinite;
        }
        @keyframes logoEnter {
            from { opacity: 0; transform: scale(.55) rotate(-14deg); }
            to { opacity: 1; transform: none; }
        }
        @keyframes logoSpin { to { rotate: 360deg; } }
        @keyframes logoBreathe { 50% { opacity: .8; scale: 1.08; } }
        @keyframes logoShine { 0% { transform: translateX(-100%); } 35%, 100% { transform: translateX(100%); } }
        @keyframes logoTwinkle {
            0%, 100% { opacity: .15; transform: scale(.6); }
            50% { opacity: 1; transform: scale(1.15); }
        }
        @media (prefers-reduced-motion: reduce) {
            .logo-motion, .logo-motion *, .logo-motion__shine::after { animation: none !important; }
            .logo-motion__ring, .logo-motion__star { opacity: 0; }
        }
    </style>
@endonce
<span class="logo-motion" aria-hidden="true">
    <span class="logo-motion__halo"></span>
    <img class="logo-motion__mark" src="/images/pindo_logo_circle.webp" alt="" width="512" height="512">
    <span class="logo-motion__ring"></span>
    <span class="logo-motion__shine"></span>
    <svg class="logo-motion__star" viewBox="0 0 100 100" fill="#E0FBFF"><path d="M50 0 C51 40 60 49 100 50 C60 51 51 60 50 100 C49 60 40 51 0 50 C40 49 49 40 50 0Z"/></svg>
</span>
