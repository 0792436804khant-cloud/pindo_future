<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/**
 * Sends visitors of the public site to the official domain (the host of APP_URL), so search
 * engines index one address only.
 *
 * - www.<domain> always moves to <domain>.
 * - On the old Railway address only the site pages move. The API, files, webhooks, the APK
 *   download and the admin panels stay on every host, so apps already installed keep working.
 * - Does nothing while APP_URL still points at a Railway or local address.
 */
class RedirectToCanonicalHost
{
    /** Site pages that move to the official domain (paths as Request::is() sees them). */
    private const SITE_PAGES = ['/', 'privacy', 'teacher/*', 'app'];

    public function handle(Request $request, Closure $next): Response
    {
        $canonical = self::canonicalHost();
        if ($canonical === null || ! $request->isMethodSafe()) {
            return $next($request);
        }

        $host = strtolower($request->getHost());
        $fromWww = $host === 'www.' . $canonical;
        $fromRailway = str_ends_with($host, '.up.railway.app') && $request->is(...self::SITE_PAGES);

        if (! $fromWww && ! $fromRailway) {
            return $next($request);
        }

        return redirect()->away('https://' . $canonical . $request->getRequestUri(), 301);
    }

    /** The official domain without "www.", or null while APP_URL is not a custom domain. */
    public static function canonicalHost(): ?string
    {
        $host = strtolower((string) parse_url((string) config('app.url'), PHP_URL_HOST));

        if ($host === '' || str_ends_with($host, '.up.railway.app')
            || in_array($host, ['localhost', '127.0.0.1'], true) || ! str_contains($host, '.')) {
            return null;
        }

        return preg_replace('/^www\./', '', $host);
    }

    /** Origin used in canonical links, the sitemap and robots.txt. */
    public static function siteOrigin(): string
    {
        $canonical = self::canonicalHost();

        return $canonical !== null ? 'https://' . $canonical : rtrim(url('/'), '/');
    }
}
