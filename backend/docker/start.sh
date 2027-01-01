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

# The web processes and the workers run as www-data, not root. Files written by older versions (or by
# an upload over ssh) belong to root: hand them over once. Quick when there is nothing to change.
WEB_USER=www-data
find "$STORAGE_PUBLIC" storage bootstrap/cache ! -user "$WEB_USER" -exec chown -h "$WEB_USER:$WEB_USER" {} + \
    || log "WARNING: some files could not be handed to $WEB_USER"
artisan() { su-exec "$WEB_USER" php artisan "$@"; }

# Background workers (restart automatically if they exit).
# 1) Urgent: live-class alerts, push notifications, attendance. Never stuck behind a long video job.
(while true; do
    artisan queue:work --queue=high-priority,attendance --tries=3 --backoff=5 --sleep=1 --max-time=3600 || true
    sleep 3
done) &

# 2) Everything else, urgent queues first when idle.
(while true; do
    artisan queue:work --queue=high-priority,attendance,default,media-processing --tries=3 --backoff=5 --sleep=3 --max-time=3600 || true
    sleep 3
done) &

(while true; do
    sleep 60
    artisan pindo:send-session-reminders >/dev/null 2>&1 || true
done) &

(while true; do
    sleep 60
    artisan pindo:scan-live-alerts >/dev/null 2>&1 || true
    artisan pindo:alert-late-receipts >/dev/null 2>&1 || true
    # Finished classes: absences use a class of the quota, a class the teacher missed does not.
    artisan pindo:settle-classes >/dev/null 2>&1 || true
done) &

(while true; do
    # Abandoned video uploads, and the warning before the storage volume is full.
    artisan pindo:tend-uploads >/dev/null || true
    sleep 3600
    artisan pindo:expire-subscriptions >/dev/null 2>&1 || true
done) &

# Daily database backup on the storage volume (last 7 kept, downloadable from the control center).
# Checked every hour so a restart never skips or repeats a day.
(while true; do
    sleep 600
    artisan pindo:backup-database --if-due || true
    # Recording retention set in the control center (teachers are warned 7 days before; 0 = keep forever).
    artisan pindo:expire-old-recordings || true
    # Live class measurements are kept 30 days.
    artisan live:prune-quality-samples >/dev/null || true
    # Sign-in tokens past their 180 days are refused already; remove their rows.
    artisan sanctum:prune-expired --hours=24 >/dev/null || true
    sleep 3000
done) &

# Filament formats numbers with intl; without it every table page answers 500.
php -m | grep -qi '^intl$' || log "WARNING: the intl PHP extension is missing"

# Web server: nginx in front of php-fpm. PHP's own server had 8 places, and one slow video or upload
# kept a place for its whole duration.
mkdir -p /run /tmp/nginx
chown "$WEB_USER:$WEB_USER" /tmp/nginx
sed -e "s|__FPM_MAX__|${FPM_MAX_CHILDREN:-24}|" docker/web/php-fpm.conf > /run/php-fpm.conf
sed -e "s|__PORT__|${PORT:-8080}|" -e "s|__UPLOADS__|${STORAGE_PUBLIC%/}|" docker/web/nginx.conf > /run/nginx.conf

php-fpm --nodaemonize --fpm-config /run/php-fpm.conf &
FPM=$!
nginx -t -c /run/nginx.conf
nginx -c /run/nginx.conf &
NGINX=$!

# On a new deploy: stop taking visitors, then let running requests finish.
stop() {
    log "Stopping"
    kill -QUIT "$NGINX" 2>/dev/null || true
    kill -QUIT "$FPM" 2>/dev/null || true
    wait "$NGINX" "$FPM" 2>/dev/null || true
    exit 0
}
trap stop TERM INT

log "Serving on port ${PORT:-8080} with up to ${FPM_MAX_CHILDREN:-24} PHP processes"
# If either one dies the container stops, and the host starts it again.
while kill -0 "$FPM" 2>/dev/null && kill -0 "$NGINX" 2>/dev/null; do
    sleep 2 &
    wait $! || true
done
log "FATAL: the web server stopped"
exit 1
