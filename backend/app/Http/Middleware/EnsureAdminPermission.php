<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Route guard: `admin.can:receipts.approve` (several = any of them: `admin.can:a,b`). */
class EnsureAdminPermission
{
    public function handle(Request $request, Closure $next, string ...$permissions): Response
    {
        $user = $request->user();
        $allowed = $user && $user->canAccessAdmin()
            && collect($permissions)->contains(fn (string $p) => $user->hasAdminPermission($p));

        if (! $allowed) {
            return response()->json([
                'status' => 'error',
                'message' => 'ليست لديك صلاحية تنفيذ هذا الإجراء.',
                'required_permission' => implode('|', $permissions),
            ], 403);
        }

        return $next($request);
    }
}
