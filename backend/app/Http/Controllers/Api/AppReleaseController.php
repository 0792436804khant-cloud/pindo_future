<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Services\AndroidReleaseService;
use Illuminate\Http\JsonResponse;

/**
 * Public, read-only release information used by installed apps to offer updates.
 * It takes no input and exposes nothing private, so it needs no validation or policy.
 */
class AppReleaseController extends Controller
{
    public function android(AndroidReleaseService $releases): JsonResponse
    {
        return response()
            ->json(['data' => $releases->current()])
            ->header('Cache-Control', 'no-cache, must-revalidate');
    }
}
