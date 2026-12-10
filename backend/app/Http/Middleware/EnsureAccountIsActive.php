<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Every authenticated API request: a suspended account is signed out at once, and the account's
 * last activity is refreshed (at most every 5 minutes, to keep writes cheap).
 */
class EnsureAccountIsActive
{
    public function handle(Request $request, Closure $next): Response
    {
        // Runs in the api group, before route auth: resolve the Sanctum user directly.
        $user = $request->user('sanctum');

        if ($user && $user->isSuspended()) {
            $user->currentAccessToken()?->delete();

            return response()->json([
                'status' => 'error',
                'message' => 'تم تجميد هذا الحساب من طرف إدارة المنصة. تواصل مع الدعم لمعرفة التفاصيل.',
                'account_suspended' => true,
            ], 403);
        }

        if ($user && ($user->last_active_at === null || $user->last_active_at->lt(now()->subMinutes(5)))) {
            $user->forceFill(['last_active_at' => now()])->saveQuietly();
        }

        return $next($request);
    }
}
