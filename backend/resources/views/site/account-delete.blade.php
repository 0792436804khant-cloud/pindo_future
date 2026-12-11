<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <meta name="robots" content="noindex">
    <title>حذف الحساب | Pindo Future DZ</title>
    <link rel="icon" type="image/png" href="/images/pindo_logo_badge.png">
    <script src="https://cdn.tailwindcss.com"></script>
    <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" rel="stylesheet">
    <style>
        body { background-color: #050814; color: #F8FAFC; font-family: 'Cairo', sans-serif; }
    </style>
</head>
<body class="min-h-screen antialiased">
    <header class="border-b border-white/10 bg-slate-950/80 backdrop-blur-xl px-4 py-4">
        <div class="max-w-3xl mx-auto flex items-center justify-between">
            <a href="/" class="flex items-center gap-2.5">
                <img src="/images/pindo_logo_badge.png" alt="Pindo Future" class="w-9 h-9 rounded-xl">
                <span class="font-black text-base text-white">Pindo <span class="text-cyan-400">Future</span></span>
            </a>
            <a href="/" class="text-xs font-bold text-cyan-400 hover:text-cyan-300">العودة للرئيسية ←</a>
        </div>
    </header>

    <main class="max-w-3xl mx-auto px-4 py-12 space-y-8">
        <div class="space-y-2">
            <h1 class="text-3xl font-black text-white">حذف حساب Pindo Future</h1>
            <p class="text-sm text-slate-400" lang="fr" dir="ltr">Suppression du compte Pindo Future — Account deletion</p>
        </div>

        @if (!empty($deleted))
            <section class="rounded-3xl bg-emerald-950/60 border border-emerald-400/30 p-6 space-y-2" role="status">
                <h2 class="text-lg font-extrabold text-emerald-300">تم حذف حسابك نهائياً</h2>
                <p class="text-sm text-slate-300 leading-relaxed">حُذف حسابك وبياناتك الشخصية المرتبطة به، وأُغلقت كل جلسات الدخول على أجهزتك.</p>
                <p class="text-sm text-slate-400" lang="fr" dir="ltr">Votre compte et vos données personnelles ont été supprimés définitivement.</p>
            </section>
        @else
            <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-3">
                <h2 class="text-lg font-extrabold text-cyan-300">1. من داخل التطبيق (الطريقة الأسهل)</h2>
                <ol class="text-sm text-slate-300 leading-relaxed list-decimal pr-5 space-y-1">
                    <li>افتح تطبيق Pindo Future وسجّل الدخول.</li>
                    <li>افتح <strong>إعدادات الحساب</strong>.</li>
                    <li>اضغط <strong>حذف الحساب</strong> ثم أكّد.</li>
                </ol>
            </section>

            <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-4">
                <h2 class="text-lg font-extrabold text-cyan-300">2. من هذه الصفحة (إن لم يعد التطبيق لديك)</h2>

                @if ($errors->any())
                    <div class="rounded-2xl bg-rose-950/60 border border-rose-400/30 p-4 text-sm text-rose-200" role="alert">
                        @foreach ($errors->all() as $error)
                            <p>{{ $error }}</p>
                        @endforeach
                    </div>
                @endif

                <form method="POST" action="{{ route('site.account.delete.destroy') }}" class="space-y-4">
                    @csrf
                    <div class="space-y-1">
                        <label for="email" class="text-sm font-bold text-slate-200">البريد الإلكتروني للحساب</label>
                        <input id="email" name="email" type="email" required autocomplete="email" dir="ltr"
                               value="{{ old('email') }}"
                               class="w-full rounded-xl bg-slate-950 border border-white/15 px-4 py-3 text-white focus:border-cyan-400 focus:outline-none">
                    </div>
                    <div class="space-y-1">
                        <label for="password" class="text-sm font-bold text-slate-200">كلمة المرور</label>
                        <input id="password" name="password" type="password" required autocomplete="current-password" dir="ltr"
                               class="w-full rounded-xl bg-slate-950 border border-white/15 px-4 py-3 text-white focus:border-cyan-400 focus:outline-none">
                    </div>
                    <label class="flex items-start gap-3 text-sm text-slate-300">
                        <input type="checkbox" name="confirm" value="1" required class="mt-1 w-4 h-4 accent-rose-500">
                        <span>أفهم أن الحذف نهائي ولا يمكن التراجع عنه، وأنني سأفقد الوصول إلى اشتراكاتي ودروسي.</span>
                    </label>
                    <button type="submit" class="w-full rounded-xl bg-rose-600 hover:bg-rose-500 px-4 py-3 font-extrabold text-white">
                        حذف حسابي نهائياً
                    </button>
                </form>
                <p class="text-xs text-slate-400">نسيت كلمة المرور؟ استرجعها من شاشة الدخول في التطبيق أولاً، ثم عُد إلى هذه الصفحة.</p>
            </section>
        @endif

        <section class="rounded-3xl bg-slate-900/70 border border-white/10 p-6 space-y-3">
            <h2 class="text-lg font-extrabold text-cyan-300">ما الذي يُحذف؟</h2>
            <ul class="text-sm text-slate-300 leading-relaxed list-disc pr-5 space-y-1">
                <li>الحساب وبيانات الملف الشخصي: الاسم، البريد الإلكتروني، الهاتف، الولاية والمستوى الدراسي.</li>
                <li>الاشتراكات في الأفواج، وإيصالات الدفع المرفوعة، والرسائل والملاحظات، وروابط ولي الأمر بالتلميذ.</li>
                <li>جلسات الدخول على كل الأجهزة.</li>
            </ul>
            <p class="text-sm text-slate-300 leading-relaxed">يتم الحذف فوراً عند التأكيد. المبالغ المدفوعة سابقاً لا تُسترجع آلياً بالحذف.</p>
            <p class="text-sm text-slate-400" lang="fr" dir="ltr">
                Le compte et les données associées (profil, inscriptions, reçus, messages, liens parent-élève) sont supprimés immédiatement après confirmation.
            </p>
        </section>

        <p class="text-xs text-slate-500">لمزيد من التفاصيل راجع <a href="/privacy" class="text-cyan-400 hover:text-cyan-300">سياسة الخصوصية</a>.</p>
    </main>
</body>
</html>
