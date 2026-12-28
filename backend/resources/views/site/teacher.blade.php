<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>{{ $teacher ? $teacher->name . ' | Pindo Future' : 'صفحة الأستاذ | Pindo Future' }}</title>
    <link rel="icon" type="image/png" href="/images/pindo_logo_badge.png">
    @if ($teacher)
        @include('site.partials.seo', [
            'seoTitle' => $teacher->name . ' | Pindo Future',
            'seoDescription' => \Illuminate\Support\Str::limit($teacher->teacherPlatform?->headline ?: ('الأستاذ ' . $teacher->name . ' على منصة Pindo Future: حصص مباشرة وأفواج دراسية.'), 160),
            'seoPath' => '/teacher/' . rawurlencode((string) $teacher->teacher_id),
            'seoType' => 'profile',
        ])
        @if ($teacher->suspended_at || ! $teacher->is_verified)
            <meta name="robots" content="noindex">
        @endif
    @else
        <meta name="robots" content="noindex">
    @endif
    <script src="https://cdn.tailwindcss.com"></script>
    <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" rel="stylesheet">
    <style>
        body { background-color: #050814; color: #F8FAFC; font-family: 'Cairo', sans-serif; }
        .glass-card {
            background: linear-gradient(145deg, rgba(15, 23, 42, 0.8), rgba(9, 13, 28, 0.94));
            backdrop-filter: blur(18px);
            border: 1px solid rgba(255, 255, 255, 0.1);
        }
    </style>
</head>
<body class="min-h-screen antialiased flex flex-col">
    <header class="border-b border-white/10 bg-slate-950/80 backdrop-blur-xl px-4 py-3.5">
        <div class="max-w-5xl mx-auto flex items-center justify-between">
            <a href="/" class="flex items-center gap-2.5">
                <img src="/images/pindo_logo_badge.png" alt="Pindo Future" class="w-9 h-9 rounded-xl">
                <span class="font-black text-base text-white">Pindo <span class="text-cyan-400">Future</span></span>
            </a>
            <a href="/app/" class="px-4 py-2 rounded-xl bg-cyan-400 text-slate-950 font-black text-xs hover:bg-cyan-300 transition-all">
                فتح التطبيق ←
            </a>
        </div>
    </header>

    <main class="flex-1 max-w-5xl w-full mx-auto px-4 py-12">
        @if (!$teacher)
            <div class="glass-card rounded-3xl p-10 text-center space-y-4">
                <div class="text-4xl">🔎</div>
                <h1 class="text-2xl font-black text-white">لم يتم العثور على صفحة الأستاذ ({{ $teacherId }})</h1>
                <p class="text-sm text-slate-400">قد يكون المعرف غير صحيح أو لم يقم الأستاذ بتفعيل منصته بعد.</p>
                <a href="/" class="inline-block px-6 py-3 rounded-xl bg-cyan-400 text-slate-950 font-black text-xs">العودة إلى الرئيسية</a>
            </div>
        @else
            <div class="glass-card rounded-3xl p-8 space-y-6">
                {{-- The app opens on this teacher's page after signing in. --}}
                @php($openInApp = '/app/?teacher=' . rawurlencode((string) $teacher->teacher_id))
                <div class="flex flex-col sm:flex-row sm:items-center justify-between gap-4 border-b border-white/10 pb-6">
                    <div>
                        <div class="flex items-center gap-2">
                            <h1 class="text-2xl sm:text-3xl font-black text-white">{{ $teacher->name }}</h1>
                            @if ($teacher->is_verified)
                                <span class="px-2.5 py-0.5 rounded-full bg-cyan-500/20 text-cyan-300 border border-cyan-400/30 text-xs font-extrabold">✓ أستاذ معتمد</span>
                            @endif
                        </div>
                        <p class="text-sm text-cyan-300 font-bold mt-1">{{ $teacher->teacherPlatform?->headline ?? 'أستاذ تعليم إلكتروني عبر منصة Pindo Future' }}</p>
                        <div class="text-xs font-mono text-slate-400 mt-1">ID: {{ $teacher->teacher_id }}</div>
                    </div>
                    <a href="{{ $openInApp }}" class="px-6 py-3 rounded-xl bg-gradient-to-r from-cyan-400 to-emerald-400 text-slate-950 font-black text-xs text-center">
                        الانضمام عبر التطبيق ←
                    </a>
                </div>

                @if ($teacher->teacherPlatform?->bio)
                    <p class="text-sm text-slate-300 leading-relaxed">{{ $teacher->teacherPlatform->bio }}</p>
                @endif

                <div>
                    <h2 class="text-lg font-black text-white mb-4">الأفواج التعليمية النشطة ({{ $cohorts->count() }})</h2>
                    @if ($cohorts->isEmpty())
                        <div class="rounded-2xl bg-slate-900/70 border border-white/5 p-6 text-center text-xs text-slate-400">
                            لا توجد أفواج مفتوحة الآن. تابع صفحة الأستاذ في التطبيق ليصلك إشعار عند فتح فوج جديد.
                        </div>
                    @else
                        <div class="grid grid-cols-1 sm:grid-cols-2 gap-4">
                            @foreach ($cohorts as $cohort)
                                <div class="rounded-2xl bg-slate-900/80 border border-white/10 p-5 space-y-2">
                                    <div class="flex items-center justify-between">
                                        <span class="font-extrabold text-sm text-white">{{ $cohort->name }}</span>
                                        <span class="text-xs font-mono font-bold text-amber-400">{{ $cohort->isFree() ? 'مجاني' : number_format($cohort->mainPrice(), 0) . ' دج' }}</span>
                                    </div>
                                    <div class="text-xs text-cyan-300">{{ $cohort->subject }} • {{ $cohort->academic_level }}</div>
                                    @unless ($cohort->isFree())
                                        <ul class="text-[11px] text-slate-300 space-y-0.5">
                                            @foreach ($cohort->offers() as $offer)
                                                <li>{{ $offer['name'] }}: {{ $offer['price_dzd'] > 0 ? number_format($offer['price_dzd'], 0) . ' دج' : 'مجاني' }}</li>
                                            @endforeach
                                        </ul>
                                    @endunless
                                    <div class="text-[11px] text-slate-400 font-mono">{{ $cohort->cohort_code }}</div>
                                    <a href="{{ $openInApp . '&cohort=' . $cohort->id }}" class="block text-center px-4 py-2.5 rounded-xl bg-cyan-400 text-slate-950 font-black text-xs">انضم إلى هذا الفوج</a>
                                </div>
                            @endforeach
                        </div>
                    @endif
                </div>
            </div>
        @endif
    </main>
</body>
</html>
