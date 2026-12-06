<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Order;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\Response;

/**
 * Serves payment receipt images/PDFs through short-lived signed URLs (see Order::receiptViewUrl).
 * The `signed` route middleware rejects expired or tampered links before this runs.
 */
class ReceiptMediaController extends Controller
{
    public function show(int $orderId): Response
    {
        $order = Order::findOrFail($orderId);
        $path = ltrim((string) $order->receipt_image_path, '/');

        if ($path === '' || str_contains($path, '..') || ! str_starts_with($path, 'receipts/')) {
            abort(404);
        }

        $disk = Storage::disk('public');
        if (! $disk->exists($path)) {
            abort(404, 'ملف الوصل غير موجود.');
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
