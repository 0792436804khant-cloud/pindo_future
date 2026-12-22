<?php

namespace App\Http\Controllers\Web;

use App\Http\Controllers\Controller;
use App\Services\Site\SitemapService;
use Illuminate\Http\Response;

/** robots.txt and sitemap.xml for search engines (public, read only). */
class SeoController extends Controller
{
    public function __construct(private readonly SitemapService $sitemap)
    {
    }

    public function robots(): Response
    {
        return response($this->sitemap->robotsTxt(), 200, [
            'Content-Type' => 'text/plain; charset=UTF-8',
            'Cache-Control' => 'public, max-age=3600',
        ]);
    }

    public function sitemap(): Response
    {
        return response()->view('site.sitemap', ['entries' => $this->sitemap->entries()], 200, [
            'Content-Type' => 'application/xml; charset=UTF-8',
            'Cache-Control' => 'public, max-age=3600',
        ]);
    }
}
