<?php

namespace App\Http\Middleware;

use App\Models\Role;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Buying and joining a course is for student accounts: a teacher could otherwise sell to themself. */
class EnsureUserIsStudent
{
    public function handle(Request $request, Closure $next): Response
    {
        if (! $request->user()?->hasRole(Role::STUDENT)) {
            return response()->json([
                'status' => 'error',
                'message' => 'هذه العملية متاحة لحسابات التلاميذ فقط.',
            ], 403);
        }

        return $next($request);
    }
}
