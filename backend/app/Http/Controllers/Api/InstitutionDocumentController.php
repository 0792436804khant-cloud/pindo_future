<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Institution;
use App\Services\Institutions\InstitutionService;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/**
 * Serves an institution owner's ID card through a short-lived signed link
 * (InstitutionService::idDocumentUrl). The `signed` middleware rejects expired or altered links.
 */
class InstitutionDocumentController extends Controller
{
    public function show(int $institutionId): Response
    {
        $institution = Institution::findOrFail($institutionId);
        $path = ltrim((string) $institution->id_document_path, '/');

        if ($path === '' || str_contains($path, '..') || ! str_starts_with($path, InstitutionService::ID_DOCUMENT_DIR . '/')) {
            abort(404);
        }

        $disk = Storage::disk('public');
        if (! $disk->exists($path)) {
            abort(404, 'الملف غير موجود.');
        }

        $mime = $disk->mimeType($path) ?: 'application/octet-stream';
        if (! in_array($mime, ['image/jpeg', 'image/png', 'image/webp', 'application/pdf'], true)) {
            $mime = 'application/octet-stream';
        }

        return $disk->response($path, basename($path), [
            'Content-Type' => $mime,
            'Cache-Control' => 'private, no-store, max-age=0',
            'X-Content-Type-Options' => 'nosniff',
            'Content-Security-Policy' => "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'",
        ], 'inline');
    }
}
