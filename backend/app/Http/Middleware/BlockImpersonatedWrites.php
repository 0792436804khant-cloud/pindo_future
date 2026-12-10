<?php

namespace App\Http\Middleware;

use App\Services\Admin\ImpersonationService;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Support staff looking at an account through impersonation can only read: any request that
 * would change something (including joining a live class) is refused.
 */
class BlockImpersonatedWrites
{
    private const ALLOWED_WRITES = ['api/v1/auth/logout', 'api/v1/auth/impersonation/end'];

    public function handle(Request $request, Closure $next): Response
    {
        $token = $request->user('sanctum')?->currentAccessToken();

        if (ImpersonationService::isImpersonationToken($token)) {
            $path = trim($request->path(), '/');
            $isWrite = ! in_array($request->method(), ['GET', 'HEAD', 'OPTIONS'], true);

            // Joining a live class is a POST (token request), so it is refused here as well.
            if ($isWrite && ! in_array($path, self::ALLOWED_WRITES, true)) {
                return response()->json([
                    'status' => 'error',
                    'message' => 'وضع المشاهدة فقط: لا يمكن تنفيذ أي تعديل أثناء الدخول بصفة المستخدم.',
                    'impersonation' => true,
                ], 403);
            }
        }

        return $next($request);
    }
}
