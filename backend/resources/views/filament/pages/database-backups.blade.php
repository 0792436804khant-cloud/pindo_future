<x-filament-panels::page>
    <x-filament::section>
        <div style="line-height: 1.8; font-size: 0.9rem;">
            تُؤخذ نسخة كاملة من قاعدة البيانات تلقائيًا كل يوم (الحسابات، الاشتراكات، الطلبات والوصولات، الأفواج والحصص)،
            وتُحفظ آخر {{ \App\Services\Admin\DatabaseBackupService::KEEP }} نسخ على قرص الخادم.
            <strong>نزّل نسخة إلى حاسوبك مرة في الأسبوع على الأقل</strong>، فهي الضمان الوحيد إن فُقد قرص الخادم.
            ملفات الفيديو والصور المرفوعة غير مشمولة.
        </div>
    </x-filament::section>

    <x-filament::section>
        @php($backups = $this->getBackups())
        @if (count($backups) === 0)
            <p style="opacity: 0.7;">لا توجد نسخ بعد. تُؤخذ أول نسخة تلقائيًا خلال ساعة من تشغيل الخادم، أو اضغط «خذ نسخة الآن».</p>
        @else
            <table style="width: 100%; border-collapse: collapse; font-size: 0.9rem;">
                <thead>
                    <tr style="text-align: start; opacity: 0.7;">
                        <th style="padding: 8px; text-align: start;">التاريخ</th>
                        <th style="padding: 8px; text-align: start;">الحجم</th>
                        <th style="padding: 8px; text-align: start;">الملف</th>
                        <th style="padding: 8px;"></th>
                    </tr>
                </thead>
                <tbody>
                    @foreach ($backups as $backup)
                        <tr style="border-top: 1px solid rgba(127,127,127,0.25);">
                            <td style="padding: 8px;">{{ $backup['created_at'] }}</td>
                            <td style="padding: 8px;">{{ $backup['size'] }}</td>
                            <td style="padding: 8px; font-family: monospace; font-size: 0.8rem;" dir="ltr">{{ $backup['name'] }}</td>
                            <td style="padding: 8px; text-align: end;">
                                <x-filament::button size="sm" icon="heroicon-o-arrow-down-tray" wire:click="download('{{ $backup['name'] }}')">
                                    تنزيل
                                </x-filament::button>
                            </td>
                        </tr>
                    @endforeach
                </tbody>
            </table>
        @endif
    </x-filament::section>
</x-filament-panels::page>
