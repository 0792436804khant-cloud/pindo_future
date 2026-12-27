<?php

namespace App\Support;

use Illuminate\Http\Request;
use Illuminate\Support\Facades\Storage;
use Symfony\Component\HttpFoundation\BinaryFileResponse;
use Symfony\Component\HttpFoundation\Response;

/**
 * Sends a big file of the uploads volume after the caller has checked the permission.
 *
 * In production PHP only answers "nginx, send this file" (X-Accel-Redirect to the internal
 * /_uploads/ address of docker/web/nginx.conf), so a student on a slow connection does not hold a
 * PHP process for the length of a video. Everywhere else PHP sends the file, seeking included.
 */
class FileDelivery
{
    /** @param array<string, string> $headers */
    public static function send(Request $request, string $file, array $headers = []): Response
    {
        $uploads = rtrim(Storage::disk('public')->path(''), '/\\') . DIRECTORY_SEPARATOR;

        // PINDO_SENDS_FILES is set by nginx itself; a visitor cannot send it.
        if ($request->server('PINDO_SENDS_FILES') === '1' && str_starts_with($file, $uploads)) {
            $relative = str_replace('\\', '/', substr($file, strlen($uploads)));
            $address = implode('/', array_map(rawurlencode(...), explode('/', $relative)));

            return new Response('', 200, $headers + ['X-Accel-Redirect' => '/_uploads/' . $address]);
        }

        return new BinaryFileResponse($file, 200, $headers, false, null, false, false);
    }
}
