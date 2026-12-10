<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

/**
 * Legacy /admin/api/* endpoints: only for a signed-in control-center session (super admin or
 * staff). Pages themselves now live in the control center (/control).
 */
class EnsureAdminWebSession
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = Auth::user();

        if (! $user || ! $user->canAccessAdmin()) {
            if ($request->expectsJson() || $request->is('admin/api/*')) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'غير مصرح بالدخول. يجب تسجيل الدخول كمدير منصة.',
                ], 401);
            }

            return redirect()->route('admin.login');
        }

        return $next($request);
    }
}
