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

        $middleware->validateCsrfTokens(except: [
            'api/*',
        ]);
        $middleware->alias([
            'admin' => \App\Http\Middleware\EnsureUserIsAdmin::class,
            'admin.web' => \App\Http\Middleware\EnsureAdminWebSession::class,
            'teacher' => \App\Http\Middleware\EnsureUserIsTeacher::class,
            'parent' => \App\Http\Middleware\EnsureUserIsParent::class,
        ]);
    })
    ->withExceptions(function (Exceptions $exceptions) {
        // Live streaming credentials missing/weak: fail closed with a clear 503 instead of a 500.
        $exceptions->render(function (\App\Services\Streaming\StreamingNotConfiguredException $e) {
            report($e);

            return response()->json([
                'status' => 'error',
                'message' => 'خدمة البث المباشر غير مهيأة حالياً على الخادم. يرجى التواصل مع الإدارة.',
            ], 503);
        });
    })->create();
