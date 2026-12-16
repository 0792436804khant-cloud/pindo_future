<?php

namespace App\Http\Middleware;

use App\Models\Role;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Language school and academy owner accounts only. */
class EnsureUserIsInstitution
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();

        if (! $user || $user->role !== Role::INSTITUTION) {
            return response()->json([
                'status' => 'error',
                'message' => 'هذه الصفحة خاصة بحسابات المدارس والأكاديميات.',
            ], 403);
        }

        if ($user->ownedInstitution === null) {
            return response()->json([
                'status' => 'error',
                'message' => 'لا توجد مؤسسة مرتبطة بهذا الحساب.',
            ], 404);
        }

        return $next($request);
    }
}
