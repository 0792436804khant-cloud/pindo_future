<?php

use App\Http\Controllers\Control\ExportController;
use App\Http\Controllers\Web\AccountDeletionController;
use App\Http\Controllers\Web\AdminPanelController;
use App\Http\Controllers\Web\SeoController;
use App\Http\Controllers\Web\SiteWebController;
use Illuminate\Support\Facades\Route;

// Official Pindo Future Marketing & Product Website ("مستقبل التعليم في الجزائر | Future Generation of Education DZ")
Route::get('/', [SiteWebController::class, 'home'])->name('site.home');
Route::get('/privacy', [SiteWebController::class, 'privacy'])->name('site.privacy');
Route::get('/teacher/{teacherId}', [SiteWebController::class, 'teacherShowcase'])->name('site.teacher');
Route::get('/download', [SiteWebController::class, 'download'])->name('site.download');
Route::get('/download/android', [SiteWebController::class, 'downloadAndroid'])->name('site.download.android');

// Search engines
Route::get('/robots.txt', [SeoController::class, 'robots'])->name('site.robots');
Route::get('/sitemap.xml', [SeoController::class, 'sitemap'])->name('site.sitemap');

// Account deletion page (Google Play "delete account" URL).
Route::get('/account/delete', [AccountDeletionController::class, 'show'])->name('site.account.delete');
Route::post('/account/delete', [AccountDeletionController::class, 'destroy'])
    ->middleware('throttle:10,1')
    ->name('site.account.delete.destroy');

// Omnichannel Flutter Web PWA Application (/app/)
Route::get('/app', function () {
    return redirect('/app/');
});

Route::get('/app/', function () {
    $flutterEntry = public_path('app/index.html');
    if (file_exists($flutterEntry)) {
        return response()->file($flutterEntry, [
            'Content-Type' => 'text/html; charset=UTF-8',
            'Cache-Control' => 'no-cache, must-revalidate',
        ]);
    }

    return redirect()->route('site.home');
})->name('app.home');

// Admin Web Authentication
Route::prefix('admin')->group(function () {
    Route::get('/login', [AdminPanelController::class, 'loginView'])->name('admin.login');
    Route::post('/login', [AdminPanelController::class, 'loginSubmit'])->name('admin.login.submit');
    Route::post('/logout', [AdminPanelController::class, 'logout'])->name('admin.logout');

    // Secure Admin Operations Portal (Protected by admin.web session middleware)
    Route::middleware(['admin.web'])->group(function () {
        Route::get('/', function () {
            return redirect()->route('admin.dashboard');
        });

        Route::get('/dashboard', [AdminPanelController::class, 'dashboardView'])->name('admin.dashboard');

        // Live Operations Real-Time Telemetry & Dispatch API (Polled every 3-5 seconds)
        Route::prefix('api')->group(function () {
            Route::get('/telemetry', [AdminPanelController::class, 'telemetry'])->name('admin.api.telemetry')->middleware('admin.can:dashboard.view');
            Route::post('/teachers/{id}/approve', [AdminPanelController::class, 'approveTeacher'])->name('admin.api.teachers.approve')->middleware('admin.can:teachers.approve');
            Route::post('/teachers/{id}/reject', [AdminPanelController::class, 'rejectTeacher'])->name('admin.api.teachers.reject')->middleware('admin.can:teachers.approve');
            Route::post('/subscriptions/{id}/approve', [AdminPanelController::class, 'approveSubscription'])->name('admin.api.subscriptions.approve')->middleware('admin.can:receipts.approve');
            Route::post('/subscriptions/{id}/reject', [AdminPanelController::class, 'rejectSubscription'])->name('admin.api.subscriptions.reject')->middleware('admin.can:receipts.approve');
            Route::post('/payouts/{id}/approve', [AdminPanelController::class, 'approvePayout'])->name('admin.api.payouts.approve')->middleware('admin.can:payouts.approve');
            Route::post('/payouts/{id}/reject', [AdminPanelController::class, 'rejectPayout'])->name('admin.api.payouts.reject')->middleware('admin.can:payouts.approve');
            Route::post('/sessions/{id}/terminate', [AdminPanelController::class, 'terminateSession'])->name('admin.api.sessions.terminate')->middleware('admin.can:live.terminate');
        });
    });
});

// Control center CSV exports (same session as the Filament panel at /control)
Route::get('/control-exports/{type}', ExportController::class)
    ->middleware([\App\Http\Middleware\Control\EnforceIdleTimeout::class, 'throttle:20,1'])
    ->where('type', '[a-z]+')
    ->name('control.exports');
