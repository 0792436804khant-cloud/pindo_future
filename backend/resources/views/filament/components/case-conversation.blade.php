@php($messages = $getState() ?? collect())
<div style="display:flex;flex-direction:column;gap:.75rem;max-height:32rem;overflow-y:auto">
    @forelse ($messages as $message)
        <div style="max-width:85%;padding:.625rem .875rem;border-radius:.75rem;border:1px solid rgba(128,128,128,.25);{{ $message->from_staff ? 'align-self:flex-end;background:rgba(59,130,246,.12)' : 'align-self:flex-start;background:rgba(128,128,128,.10)' }}">
            <div style="font-size:.75rem;opacity:.7;margin-bottom:.25rem">
                {{ $message->from_staff ? 'الإدارة' . ($message->sender ? ": {$message->sender->name}" : '') : ($message->sender?->name ?? 'حساب محذوف') }}
                · {{ $message->created_at?->copy()->timezone('Africa/Algiers')->format('Y-m-d H:i') }}
            </div>
            @if (filled($message->body))
                <div style="white-space:pre-wrap;overflow-wrap:anywhere">{{ $message->body }}</div>
            @endif
            @if ($url = $message->imageUrl())
                <a href="{{ $url }}" target="_blank" rel="noopener">
                    <img src="{{ $url }}" alt="صورة مرفقة" loading="lazy" style="max-height:14rem;border-radius:.5rem;margin-top:.5rem">
                </a>
            @endif
        </div>
    @empty
        <div style="opacity:.7">لا توجد رسائل بعد.</div>
    @endforelse
</div>
