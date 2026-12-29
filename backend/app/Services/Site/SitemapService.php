<?php

namespace App\Services\Site;

use App\Http\Middleware\RedirectToCanonicalHost;
use App\Models\Role;
use App\Models\User;

/**
 * Pages search engines may index: the public site, the web app entry and the showcase page of
 * every verified, active teacher. Everything is listed on the official domain.
 */
class SitemapService
{
    /** Search engines read at most 50,000 addresses per sitemap. */
    public const MAX_TEACHER_PAGES = 45000;

    /** Paths robots.txt keeps out of search results. */
    public const PRIVATE_PATHS = ['/api/', '/admin', '/control', '/account/delete', '/download/'];

    /**
     * @return list<array{loc: string, lastmod: ?string, changefreq: string, priority: string}>
     */
    public function entries(): array
    {
        $origin = RedirectToCanonicalHost::siteOrigin();

        $entries = [
            ['loc' => $origin . '/', 'lastmod' => null, 'changefreq' => 'weekly', 'priority' => '1.0'],
            ['loc' => $origin . '/app/', 'lastmod' => null, 'changefreq' => 'weekly', 'priority' => '0.8'],
            ['loc' => $origin . '/download', 'lastmod' => null, 'changefreq' => 'monthly', 'priority' => '0.7'],
            ['loc' => $origin . '/privacy', 'lastmod' => null, 'changefreq' => 'yearly', 'priority' => '0.2'],
        ];

        User::query()
            ->where('role', Role::TEACHER)
            ->whereNotNull('teacher_id')
            ->where('is_verified', true)
            ->whereNull('suspended_at')
            ->orderBy('id')
            ->limit(self::MAX_TEACHER_PAGES)
            ->get(['id', 'teacher_id', 'updated_at'])
            ->each(function (User $teacher) use (&$entries, $origin) {
                $entries[] = [
                    'loc' => $origin . '/teacher/' . rawurlencode((string) $teacher->teacher_id),
                    'lastmod' => $teacher->updated_at?->toDateString(),
                    'changefreq' => 'weekly',
                    'priority' => '0.6',
                ];
            });

        return $entries;
    }

    public function robotsTxt(): string
    {
        $lines = ['User-agent: *', 'Allow: /'];
        foreach (self::PRIVATE_PATHS as $path) {
            $lines[] = 'Disallow: ' . $path;
        }
        $lines[] = '';
        $lines[] = 'Sitemap: ' . RedirectToCanonicalHost::siteOrigin() . '/sitemap.xml';

        return implode("\n", $lines) . "\n";
    }
}
