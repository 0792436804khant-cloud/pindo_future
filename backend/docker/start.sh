#!/bin/sh
# Production entrypoint (Railway / docker-compose). Shared by the root and backend Dockerfiles.
#
# Every step that the app cannot run without is fatal (set -e): a failed migration must stop
# the deploy instead of serving traffic on a half-migrated database. Optional maintenance steps
# are explicitly marked non-fatal.
set -eu

cd /var/www

log() { printf '[start] %s\n' "$*"; }

# Configuration comes only from the platform environment, never from a baked .env file.
rm -f .env .env.* bootstrap/cache/*.php

STORAGE_PUBLIC="${RAILWAY_VOLUME_MOUNT_PATH:-/var/www/storage/app/public}"
for dir in \
    "$STORAGE_PUBLIC/recordings" "$STORAGE_PUBLIC/materials" "$STORAGE_PUBLIC/receipts" "$STORAGE_PUBLIC/institution_ids" \
    "$STORAGE_PUBLIC/chat_media" "$STORAGE_PUBLIC/chat_files" "$STORAGE_PUBLIC/profile_media" \
    storage/app/private storage/framework/sessions storage/framework/views \
    storage/framework/cache storage/logs bootstrap/cache; do
    mkdir -p "$dir"
done

if [ -z "${APP_KEY:-}" ]; then
    # Generating a random key here would silently invalidate every session, signed media URL
    # and encrypted value on each restart. Refuse to start instead.
    log "FATAL: APP_KEY is not set. Generate one with 'php artisan key:generate --show' and add it to the service variables."
    exit 1
fi

if [ "${APP_DEBUG:-false}" = "true" ] && [ "${APP_ENV:-production}" = "production" ]; then
    log "WARNING: APP_DEBUG=true in production exposes stack traces and secrets. Set APP_DEBUG=false."
fi

if [ -z "${RAILWAY_VOLUME_MOUNT_PATH:-}" ] && [ -n "${RAILWAY_ENVIRONMENT:-}" ]; then
    log "WARNING: no Railway volume mounted. Uploaded receipts, recordings and materials will be LOST on the next deploy."
fi

log "Discovering packages"
php artisan package:discover --ansi

log "Linking public storage"
php artisan storage:link --force || log "WARNING: storage:link failed (non-fatal)"

log "Running migrations"
php artisan migrate --force

log "Seeding production reference data"
php artisan db:seed --class=ProductionSeeder --force

php artisan pindo:expire-subscriptions || log "WARNING: subscription expiry pass failed (non-fatal)"
php artisan pindo:send-session-reminders || log "WARNING: session reminder pass failed (non-fatal)"

log "Caching configuration and routes"
php artisan config:cache
php artisan route:cache
# Compile Blade views from the deployed templates (never from stale copies).
php artisan view:clear
php artisan view:cache
php artisan filament:optimize || log "WARNING: filament:optimize failed (non-fatal)"

# Background workers (restart automatically if they exit).
# 1) Urgent: live-class alerts, push notifications, attendance. Never stuck behind a long video job.
(while true; do
    php artisan queue:work --queue=high-priority,attendance --tries=3 --backoff=5 --sleep=1 --max-time=3600 || true
    sleep 3
done) &

# 2) Everything else, urgent queues first when idle.
(while true; do
    php artisan queue:work --queue=high-priority,attendance,default,media-processing --tries=3 --backoff=5 --sleep=3 --max-time=3600 || true
    sleep 3
done) &

(while true; do
    sleep 60
    php artisan pindo:send-session-reminders >/dev/null 2>&1 || true
done) &

(while true; do
    sleep 60
    php artisan pindo:scan-live-alerts >/dev/null 2>&1 || true
    php artisan pindo:alert-late-receipts >/dev/null 2>&1 || true
done) &

(while true; do
    sleep 3600
    php artisan pindo:expire-subscriptions >/dev/null 2>&1 || true
done) &

# Daily database backup on the storage volume (last 7 kept, downloadable from the control center).
# Checked every hour so a restart never skips or repeats a day.
(while true; do
    sleep 600
    php artisan pindo:backup-database --if-due || true
    # Recording retention set in the control center (teachers are warned 7 days before; 0 = keep forever).
    php artisan pindo:expire-old-recordings || true
    # Live class measurements are kept 30 days.
    php artisan live:prune-quality-samples >/dev/null || true
    # Sign-in tokens past their 180 days are refused already; remove their rows.
    php artisan sanctum:prune-expired --hours=24 >/dev/null || true
    sleep 3000
done) &

# Filament formats numbers with intl; without it every table page answers 500.
php -m | grep -qi '^intl$' || log "WARNING: the intl PHP extension is missing"

# The built-in server is single-threaded unless PHP_CLI_SERVER_WORKERS > 1.
# Without workers, one long video stream or upload would block every other request.
export PHP_CLI_SERVER_WORKERS="${PHP_CLI_SERVER_WORKERS:-8}"

# Run PHP's built-in server directly instead of `php artisan serve`: with workers, artisan serve
# parses every stderr line for a date and crashes on multi-line output (an exception stack
# trace), taking the whole site down. server.php is the hardened router artisan serve used.
log "Serving on port ${PORT:-8080} with ${PHP_CLI_SERVER_WORKERS} workers"
cd /var/www/public
exec php -d upload_max_filesize=512M -d post_max_size=512M -d memory_limit=512M -d max_execution_time=300 \
    -S "0.0.0.0:${PORT:-8080}" /var/www/server.php
