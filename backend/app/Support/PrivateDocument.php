<?php

namespace App\Support;

use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/** Shows an identity document from a private folder. The route that calls it must be signed. */
final class PrivateDocument
{
    private const SHOWN = ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'];

    public static function show(?string $path, string $folder): Response
    {
        $path = ltrim((string) $path, '/');
        abort_if($path === '' || str_contains($path, '..') || ! str_starts_with($path, $folder . '/'), 404);
        $disk = Storage::disk('public');
        abort_unless($disk->exists($path), 404, 'الملف غير موجود.');

        $mime = $disk->mimeType($path) ?: '';

        return $disk->response($path, basename($path), [
            'Content-Type' => in_array($mime, self::SHOWN, true) ? $mime : 'application/octet-stream',
            'Cache-Control' => 'private, no-store, max-age=0',
            'X-Content-Type-Options' => 'nosniff',
            'Content-Security-Policy' => "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'",
        ], 'inline');
    }
}
