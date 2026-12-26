<?php

/**
 * Router for `php artisan serve` (PHP built-in web server) used in production on Railway.
 *
 * Laravel's default router hands every existing file under public/ straight to the built-in
 * server, which (a) serves private uploads reachable through the public/storage symlink and
 * (b) EXECUTES any .php file found there. This router only lets genuinely public, inert assets
 * through and sends everything else to Laravel (index.php), which answers 404 for those paths.
 */
$publicPath = getcwd();

$uri = urldecode(parse_url($_SERVER['REQUEST_URI'] ?? '/', PHP_URL_PATH) ?? '/');

/** Extensions that a browser or PHP could execute/render as active content. */
$activeExtensions = [
    'php', 'php3', 'php4', 'php5', 'php7', 'php8', 'phtml', 'phar', 'pht', 'phps',
    'html', 'htm', 'xhtml', 'shtml', 'svg', 'svgz', 'xml', 'js', 'mjs', 'htaccess',
];

/** Private upload folders inside the storage volume: only reachable through signed API endpoints. */
$privateStorageFolders = ['receipts', 'recordings', 'materials', 'recording_uploads', 'chunked_uploads', 'backups', 'institution_ids'];

$isStaticFileAllowed = static function (string $uri) use ($publicPath, $activeExtensions, $privateStorageFolders): bool {
    if ($uri === '/' || str_contains($uri, "\0")) {
        return false;
    }

    $requested = $publicPath . $uri;
    if (! is_file($requested)) {
        return false;
    }

    $real = realpath($requested);
    if ($real === false) {
        return false;
    }

    $basename = basename($real);
    if ($basename !== '' && $basename[0] === '.') {
        return false; // dotfiles
    }

    $extension = strtolower(pathinfo($real, PATHINFO_EXTENSION));
    if (in_array($extension, ['php', 'php3', 'php4', 'php5', 'php7', 'php8', 'phtml', 'phar', 'pht', 'phps'], true)) {
        return false; // never let the built-in server execute a PHP file directly
    }

    $storageLink = $publicPath . DIRECTORY_SEPARATOR . 'storage';
    $storageRoot = is_dir($storageLink) ? realpath($storageLink) : false;
    $normalize = static fn (string $p): string => rtrim(str_replace('\\', '/', $p), '/') . '/';

    if ($storageRoot !== false && str_starts_with($normalize($real), $normalize($storageRoot))) {
        $relative = substr($normalize($real), strlen($normalize($storageRoot)));
        $topFolder = strtolower(explode('/', $relative)[0] ?? '');

        if (in_array($topFolder, $privateStorageFolders, true)) {
            return false;
        }

        if (in_array($extension, $activeExtensions, true)) {
            return false; // user uploads must never be rendered as HTML/SVG/JS on our origin
        }
    }

    return true;
};

if ($isStaticFileAllowed($uri)) {
    return false;
}

require_once $publicPath . '/index.php';
