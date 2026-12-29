<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>تحميل تطبيق Pindo Future للأندرويد</title>
    <link rel="icon" type="image/png" href="/images/pindo_logo_badge.png">
    @include('site.partials.seo', [
        'seoTitle' => 'تحميل تطبيق Pindo Future للأندرويد',
        'seoDescription' => 'حمّل تطبيق Pindo Future على هاتف أندرويد خطوة بخطوة، أو افتحه مباشرة من المتصفح دون تحميل.',
        'seoPath' => '/download',
    ])
    <script src="https://cdn.tailwindcss.com"></script>
    <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" rel="stylesheet">
    <style>
        body { background-color: #050814; color: #F8FAFC; font-family: 'Cairo', sans-serif; }
        .glass-card { background: linear-gradient(145deg, rgba(15, 23, 42, 0.8), rgba(9, 13, 28, 0.94)); border: 1px solid rgba(255, 255, 255, 0.1); }
        [hidden] { display: none !important; }
    </style>
</head>
<body class="min-h-screen antialiased flex flex-col">
    <header class="border-b border-white/10 bg-slate-950/80 px-4 py-3.5">
        <div class="max-w-2xl mx-auto flex items-center justify-between">
            <a href="/" class="flex items-center gap-2.5">
                <img src="/images/pindo_logo_badge.png" alt="Pindo Future" class="w-9 h-9 rounded-xl">
                <span class="font-black text-base text-white">Pindo <span class="text-cyan-400">Future</span></span>
            </a>
            <a href="/app/" class="px-4 py-2 rounded-xl border border-white/15 text-white font-black text-xs">فتح دون تحميل ←</a>
        </div>
    </header>

    <main class="flex-1 max-w-2xl w-full mx-auto px-4 py-8 space-y-5">
        <h1 class="text-2xl font-black text-white text-center">تحميل تطبيق الأندرويد</h1>

        {{-- Facebook, Instagram, TikTok... open links in a window of their own that cannot save an app. --}}
        <section id="in-app-browser" hidden class="rounded-3xl p-5 space-y-3 bg-amber-500/10 border border-amber-400/40">
            <h2 class="font-black text-amber-300">افتح هذه الصفحة في Chrome أولاً</h2>
            <p class="text-sm leading-relaxed text-slate-200">أنت الآن داخل تطبيق آخر (فيسبوك، إنستغرام...)، ومنه لا يكتمل تحميل التطبيقات.</p>
            <a href="intent://{{ request()->getHttpHost() }}/download#Intent;scheme=https;package=com.android.chrome;end" class="block text-center py-3.5 rounded-xl bg-amber-400 text-slate-950 font-black text-sm">فتح في Chrome</a>
            <p class="text-xs text-slate-400">إن لم يفتح: اضغط على النقاط الثلاث ⋮ في الأعلى، ثم «فتح في المتصفح».</p>
        </section>

        <section id="iphone" hidden class="rounded-3xl p-5 space-y-3 bg-cyan-500/10 border border-cyan-400/40">
            <h2 class="font-black text-cyan-300">هاتفك آيفون</h2>
            <p class="text-sm leading-relaxed text-slate-200">ملف الأندرويد لا يعمل عليه. افتح التطبيق في Safari، ثم زر المشاركة، ثم «إضافة إلى الشاشة الرئيسية».</p>
            <a href="/app/" class="block text-center py-3.5 rounded-xl bg-cyan-400 text-slate-950 font-black text-sm">فتح التطبيق</a>
        </section>

        <section class="glass-card rounded-3xl p-6 space-y-4 text-center">
            @if ($release['available'])
                <a id="download-button" href="/download/android" class="block py-4 rounded-2xl bg-emerald-400 text-slate-950 font-black text-base">تحميل التطبيق ({{ $release['size_mb'] }} MB)</a>
                <p id="download-started" hidden class="text-sm font-bold text-emerald-300">بدأ التحميل. تابعه في إشعارات الهاتف، ثم اتبع الخطوات في الأسفل.</p>
                <p class="text-xs text-slate-400">أندرويد 7.0 أو أحدث{{ $release['version_name'] ? ' • النسخة ' . $release['version_name'] : '' }}</p>
            @else
                <p class="text-sm text-slate-300">ملف الأندرويد قيد التجهيز. استعمل التطبيق من المتصفح الآن.</p>
                <a href="/app/" class="block py-4 rounded-2xl bg-cyan-400 text-slate-950 font-black text-base">فتح التطبيق</a>
            @endif
        </section>

        <section class="glass-card rounded-3xl p-6 space-y-4">
            <h2 class="font-black text-white">بعد التحميل: التثبيت</h2>
            <ol class="space-y-3 text-sm leading-relaxed text-slate-200 list-decimal pr-5">
                <li>إذا ظهر «قد يكون الملف ضاراً»، اضغط <strong class="text-white">«تنزيل على أي حال»</strong>. تظهر هذه الرسالة لكل تطبيق يُحمَّل من موقع.</li>
                <li>عند اكتمال التحميل اضغط على <strong class="text-white">إشعار التحميل</strong>، أو افتح تطبيق <strong class="text-white">«الملفات»</strong> ثم «التنزيلات» ثم <span dir="ltr" class="font-mono text-xs">PindoFuture.apk</span>.</li>
                <li>إذا طلب الهاتف الإذن، اضغط «الإعدادات»، وفعّل <strong class="text-white">«السماح من هذا المصدر»</strong>، ثم ارجع للخلف.</li>
                <li>اضغط <strong class="text-white">«تثبيت»</strong>، وانتظر حتى يظهر «فتح».</li>
            </ol>
        </section>

        <section class="glass-card rounded-3xl p-6 space-y-4 text-sm leading-relaxed text-slate-300">
            <h2 class="font-black text-white text-base">لم يكتمل التثبيت؟</h2>
            <div><h3 class="font-black text-cyan-300">«لم يتم تثبيت التطبيق»</h3><p>وفّر 500 MB على الأقل من مساحة الهاتف. وإذا كانت عندك نسخة قديمة من Pindo Future، احذفها ثم ثبّت من جديد: حسابك وأفواجك محفوظة.</p></div>
            <div><h3 class="font-black text-cyan-300">رسالة من Play Protect</h3><p>اضغط «مزيد من التفاصيل»، ثم «التثبيت على أي حال». افعل هذا فقط للملف الذي حمّلته من {{ request()->getHttpHost() }}.</p></div>
            <div><h3 class="font-black text-cyan-300">«حدثت مشكلة أثناء تحليل الحزمة»</h3><p>الملف لم يكتمل. احذفه من «التنزيلات» وحمّله من جديد، والأفضل بشبكة Wi‑Fi.</p></div>
            <div><h3 class="font-black text-cyan-300">لم ينفع شيء؟</h3><p>استعمل التطبيق من المتصفح بنفس الحساب: <a href="/app/" class="font-black text-cyan-300 underline">فتح التطبيق دون تحميل</a>.</p></div>
        </section>
    </main>

    <script>
        (function () {
            var agent = navigator.userAgent;
            var android = /Android/i.test(agent);
            document.getElementById('in-app-browser').hidden =
                !(android && /FBAN|FBAV|FB_IAB|Instagram|musical_ly|BytedanceWebview|Snapchat|; wv\)/i.test(agent));
            document.getElementById('iphone').hidden = !/iPhone|iPad|iPod/i.test(agent);
            var button = document.getElementById('download-button');
            if (button) button.addEventListener('click', function () {
                document.getElementById('download-started').hidden = false;
            });
        })();
    </script>
</body>
</html>
