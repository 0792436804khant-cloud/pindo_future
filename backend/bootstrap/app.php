<?php

use Illuminate\Foundation\Application;
use Illuminate\Foundation\Configuration\Exceptions;
use Illuminate\Foundation\Configuration\Middleware;

return Application::configure(basePath: dirname(__DIR__))
    ->withRouting(
        web: __DIR__.'/../routes/web.php',
        api: __DIR__.'/../routes/api.php',
        commands: __DIR__.'/../routes/console.php',
        health: '/up',
        apiPrefix: 'api/v1',
    )
    ->withMiddleware(function (Middleware $middleware) {
        // Enforce TrustProxies for Reverse Proxy environments (Railway, Traefik, Cloudflare)
        $middleware->trustProxies(at: '*');

        // One public address for search engines: www and the old Railway site pages move to APP_URL's host.
        $middleware->append(\App\Http\Middleware\RedirectToCanonicalHost::class);

        $middleware->validateCsrfTokens(except: [
            'api/*',
        ]);
        $middleware->alias([
            'admin' => \App\Http\Middleware\EnsureUserIsAdmin::class,
            'admin.web' => \App\Http\Middleware\EnsureAdminWebSession::class,
            'teacher' => \App\Http\Middleware\EnsureUserIsTeacher::class,
            'parent' => \App\Http\Middleware\EnsureUserIsParent::class,
            'student' => \App\Http\Middleware\EnsureUserIsStudent::class,
            'institution' => \App\Http\Middleware\EnsureUserIsInstitution::class,
            'admin.can' => \App\Http\Middleware\EnsureAdminPermission::class,
        ]);
        $middleware->appendToGroup('api', [
            \App\Http\Middleware\EnsureAccountIsActive::class,
            \App\Http\Middleware\BlockImpersonatedWrites::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions) {
        // A refusal is an answer, not a fault of the server: keep it out of the error log.
        $exceptions->dontReport(\App\Services\Admin\AdminActionException::class);
        // Refused administrative action (wrong state, out of scope, missing reason...): readable 4xx.
        $exceptions->render(function (\App\Services\Admin\AdminActionException $e, \Illuminate\Http\Request $request) {
            if ($request->expectsJson() || $request->is('api/*') || $request->is('admin/api/*')) {
                return response()->json(['status' => 'error', 'message' => $e->getMessage()], $e->status);
            }
        });
        // The same thing sent twice at the same moment (a button pressed twice, a phone that retries):
        // the first one was saved, the second is told so instead of "Server Error".
        $exceptions->render(function (\Illuminate\Database\UniqueConstraintViolationException $e, \Illuminate\Http\Request $request) {
            if ($request->expectsJson() || $request->is('api/*')) {
                return response()->json(['status' => 'error', 'message' => 'وصلنا هذا الطلب من قبل. حدّث الصفحة لترى النتيجة.'], 409);
            }
        });
        // Live streaming credentials missing/weak: fail closed with a clear 503 instead of a 500.
        $exceptions->render(function (\App\Services\Streaming\StreamingNotConfiguredException $e) {
            report($e);

            return response()->json([
                'status' => 'error',
                'message' => 'خدمة البث المباشر غير مهيأة حالياً على الخادم. يرجى التواصل مع الإدارة.',
            ], 503);
        });
    })->create();
