<?php

namespace App\Providers;

use App\Mail\ResendTransport;
use App\Models\Institution;
use App\Models\StudyCohort;
use App\Models\TeacherPlatform;
use App\Models\User;
use App\Services\Search\SearchIndex;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\ServiceProvider;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        // Enforce HTTPS behind reverse proxies (Railway, Cloudflare, Traefik, AWS ALB)
        // Prevents Mixed Content errors and broken CSS/JS assets
        if ($this->app->environment('production') || request()->header('x-forwarded-proto') === 'https') {
            URL::forceScheme('https');
        }

        // High-concurrency per-user rate limiting so 300+ students behind a shared school/CGNAT IP
        // can join at 18:00 simultaneously without hitting IP-level 429 blocks.
        RateLimiter::for('classroom-join', function (Request $request) {
            $user = $request->user('sanctum') ?? $request->user();

            return $user
                ? Limit::perMinute(30)->by('join:u:' . $user->id)
                : Limit::perMinute(1500)->by('join:ip:' . $request->ip());
        });

        // Per address; the limits per account are in PasswordResetService.
        RateLimiter::for('password-reset', fn (Request $request) => Limit::perMinutes(10, 20)
            ->by('password-reset:' . $request->route()?->getName() . ':' . $request->ip())
            ->response(fn () => response()->json([
                'status' => 'error',
                'message' => 'طلبات كثيرة. انتظر 10 دقائق ثم حاول مرة أخرى.',
            ], 429)));

        // What the search shows changed: rebuild its index on the next search.
        $searched = [
            User::class => ['name', 'role', 'suspended_at', 'is_verified', 'teaching_subjects', 'teaching_levels', 'teacher_id'],
            TeacherPlatform::class => ['headline', 'settings'],
            Institution::class => ['name', 'status', 'headline', 'city', 'specialties', 'logo_path', 'type', 'slug'],
            StudyCohort::class => ['name', 'subject', 'stream', 'academic_level', 'description', 'is_active', 'teacher_id', 'institution_id', 'sells_live', 'sells_library', 'sells_bundle', 'free_status'],
        ];
        foreach ($searched as $model => $columns) {
            $model::saved(fn ($record) => $record->wasRecentlyCreated || $record->wasChanged($columns) ? SearchIndex::forget() : null);
            $model::deleted(fn () => SearchIndex::forget());
        }

        Mail::extend('resend', fn () => new ResendTransport((string) config('services.resend.key')));

        // Anti-spam protection against chat flood bots (200 msg/sec abuse) while allowing normal discussion.
        RateLimiter::for('chat-flood', function (Request $request) {
            $user = $request->user('sanctum') ?? $request->user();

            return Limit::perMinute(40)->by('chat:' . ($user?->id ?: $request->ip()));
        });

        // Quality samples: one batch every 30 s per participant, plus catch-up after a network cut.
        RateLimiter::for('live-telemetry', function (Request $request) {
            $user = $request->user('sanctum') ?? $request->user();

            return Limit::perMinute(12)->by('telemetry:' . ($user?->id ?: $request->ip()));
        });

        // Speaking mode: a teacher clicking through students' mics, and students re-syncing after reconnects.
        RateLimiter::for('speaking-control', function (Request $request) {
            $user = $request->user('sanctum') ?? $request->user();

            return Limit::perMinute(120)->by('speaking-control:' . ($user?->id ?: $request->ip()));
        });
        RateLimiter::for('speaking-sync', function (Request $request) {
            $user = $request->user('sanctum') ?? $request->user();

            return Limit::perMinute(10)->by('speaking-sync:' . ($user?->id ?: $request->ip()));
        });
    }
}
