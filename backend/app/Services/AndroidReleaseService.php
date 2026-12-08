<?php

namespace App\Services;

use Illuminate\Support\Facades\File;

/**
 * The signed Android APK offered on the website and to installed apps.
 *
 * The APK lives on the persistent storage volume (it is not part of the code deploy), next to a
 * small JSON file describing it:
 *   storage/app/public/downloads/pindo-future.apk
 *   storage/app/public/downloads/pindo-future.json  {"version_code": 2, "version_name": "1.0.1"}
 * Installed apps compare their own version code with version_code to offer the update.
 */
class AndroidReleaseService
{
    private readonly string $directory;

    public function __construct(?string $directory = null)
    {
        $this->directory = $directory ?? storage_path('app/public/downloads');
    }

    public function apkPath(): string
    {
        return $this->directory.DIRECTORY_SEPARATOR.'pindo-future.apk';
    }

    public function metadataPath(): string
    {
        return $this->directory.DIRECTORY_SEPARATOR.'pindo-future.json';
    }

    public function isAvailable(): bool
    {
        return File::exists($this->apkPath());
    }

    public function sizeMb(): ?float
    {
        return $this->isAvailable() ? round(File::size($this->apkPath()) / (1024 * 1024), 1) : null;
    }

    /**
     * @return array{available: bool, version_code: int|null, version_name: string|null, size_mb: float|null, download_url: string}
     */
    public function current(): array
    {
        $versionCode = null;
        $versionName = null;

        if ($this->isAvailable() && File::exists($this->metadataPath())) {
            $meta = json_decode((string) File::get($this->metadataPath()), true);
            if (is_array($meta)) {
                $versionCode = isset($meta['version_code']) && is_numeric($meta['version_code'])
                    ? (int) $meta['version_code']
                    : null;
                $versionName = isset($meta['version_name']) && is_string($meta['version_name'])
                    ? $meta['version_name']
                    : null;
            }
        }

        return [
            'available' => $this->isAvailable(),
            'version_code' => $versionCode,
            'version_name' => $versionName,
            'size_mb' => $this->sizeMb(),
            'download_url' => url('/download/android'),
        ];
    }
}
