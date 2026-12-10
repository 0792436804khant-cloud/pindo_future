<?php

namespace App\Http\Middleware\Control;

use App\Services\Admin\PlatformSettings;
use Closure;
use Filament\Facades\Filament;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Signs a control-center session out after N minutes without activity (default 30), and a
 * suspended staff account immediately. Livewire polling does not count as activity.
 */
class EnforceIdleTimeout
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = Filament::auth()->user();
        if (! $user) {
            return $next($request);
        }

        $limit = max(5, app(PlatformSettings::class)->int('security.session_idle_minutes')) * 60;
        $last = (int) $request->session()->get('control.last_activity', time());
        $expired = (time() - $last) > $limit;

        if ($expired || ! $user->canAccessAdmin()) {
            Filament::auth()->logout();
            $request->session()->invalidate();
            $request->session()->regenerateToken();

            $login = Filament::getCurrentOrDefaultPanel()->getLoginUrl();
            if ($request->hasHeader('X-Livewire')) {
                return response()->json(['message' => 'Session expired.'], 419);
            }

            return redirect($login)->with('status', 'انتهت الجلسة بسبب عدم النشاط. سجّل الدخول من جديد.');
        }

        if (! $this->isBackgroundPoll($request)) {
            $request->session()->put('control.last_activity', time());
            if ($user->last_active_at === null || $user->last_active_at->lt(now()->subMinutes(5))) {
                $user->forceFill(['last_active_at' => now()])->saveQuietly();
            }
        }

        return $next($request);
    }

    private function isBackgroundPoll(Request $request): bool
    {
        if (! $request->hasHeader('X-Livewire')) {
            return false;
        }
        foreach ((array) $request->input('components', []) as $component) {
            $calls = $component['calls'] ?? [];
            $updates = $component['updates'] ?? [];
            // wire:poll sends a "$refresh" call with no updates.
            foreach ($calls as $call) {
                if (($call['method'] ?? '') !== '$refresh') {
                    return false;
                }
            }
            if ($updates !== []) {
                return false;
            }
        }

        return true;
    }
}
