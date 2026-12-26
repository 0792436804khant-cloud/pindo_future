<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>سياسة الخصوصية وشروط الاستخدام | Pindo Future DZ</title>
    <link rel="icon" type="image/png" href="/images/pindo_logo_badge.png">
    @include('site.partials.seo', [
        'seoTitle' => 'سياسة الخصوصية وشروط الاستخدام | Pindo Future',
        'seoDescription' => 'كيف تحمي منصة Pindo Future بيانات التلاميذ والأساتذة والأولياء، وشروط استعمال المنصة.',
        'seoPath' => '/privacy',
    ])
    <script src="https://cdn.tailwindcss.com"></script>
    <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" rel="stylesheet">
    <style>
        body { background-color: #050814; color: #F8FAFC; font-family: 'Cairo', sans-serif; }
    </style>
</head>
<body class="min-h-screen antialiased">
    <header class="border-b border-white/10 bg-slate-950/80 backdrop-blur-xl px-4 py-4">
        <div class="max-w-4xl mx-auto flex items-center justify-between">
            <a href="/" class="flex items-center gap-2.5">
                <img src="/images/pindo_logo_badge.png" alt="Pindo Future" class="w-9 h-9 rounded-xl">
                <span class="font-black text-base text-white">Pindo <span class="text-cyan-400">Future</span></span>
            </a>
            <a href="/" class="text-xs font-bold text-cyan-400 hover:text-cyan-300">العودة للرئيسية ←</a>
        </div>
    </header>

    <main class="max-w-4xl mx-auto px-4 py-12 space-y-8">
        <div class="space-y-2">
            <h1 class="text-3xl font-black text-white">سياسة الخصوصية وحماية البيانات — Pindo Future DZ</h1>
            <p class="text-xs text-slate-400">متوافقة مع معايير Apple App Store و Google Play وقوانين حماية البيانات الشخصية في الجزائر.</p>
        </div>

        <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-3">
            <h2 class="text-lg font-extrabold text-cyan-300">1. البيانات التي نجمعها والغرض منها</h2>
            <p class="text-sm text-slate-300 leading-relaxed">
                تجمع منصة Pindo Future فقط البيانات الضرورية لتقديم الخدمة التعليمية: الاسم، البريد الإلكتروني، الدور (تلميذ/أستاذ/ولي أمر)، الولاية والمستوى الدراسي، بالإضافة إلى وثائق التوثيق التي يرفعها الأساتذة وإيصالات الدفع (BaridiMob / CCP) التي يرفعها التلاميذ لتفعيل اشتراكاتهم، مع معلومات التحويل (رقم حساب الدافع واسمه والمبلغ والتاريخ) التي لا تُستعمل إلا للتحقق من الدفع ولا يراها إلا فريق المراجعة.
            </p>
        </section>

        <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-3">
            <h2 class="text-lg font-extrabold text-cyan-300">2. حماية المحتوى والأمان (DRM &amp; Encryption)</h2>
            <p class="text-sm text-slate-300 leading-relaxed">
                جميع الاتصالات مشفرة ببروتوكول HTTPS/TLS وتشفير الجلسات عبر Laravel Sanctum. كما تطبق المنصة علامة مائية ديناميكية وإجراءات منع التصوير (FLAG_SECURE) داخل قاعات البث والمكتبة الرقمية لحماية حقوق الأساتذة.
            </p>
        </section>

        <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-3">
            <h2 class="text-lg font-extrabold text-cyan-300">3. حذف الحساب نهائياً والرقابة الأبوية</h2>
            <p class="text-sm text-slate-300 leading-relaxed">
                يمكن لأي مستخدم حذف حسابه وجميع بياناته الشخصية نهائياً في أي وقت من داخل إعدادات الحساب في التطبيق عبر خيار «حذف الحساب»، أو من صفحة <a href="/account/delete" class="text-cyan-400 hover:text-cyan-300">حذف الحساب</a> على الموقع. كما يقتصر ربط ولي الأمر على موافقة ومعرف التلميذ الرسمي.
            </p>
        </section>
    </main>
</body>
</html>
