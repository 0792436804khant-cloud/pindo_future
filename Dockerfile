FROM php:8.4-cli-alpine

# Use official trusted extension installer to guarantee clean Alpine compilation
COPY --from=mlocati/php-extension-installer /usr/bin/install-php-extensions /usr/local/bin/
RUN install-php-extensions pdo_pgsql redis bcmath opcache zip pcntl

# Install system utilities
RUN apk add --no-cache git curl unzip bash

# Configure PHP runtime limits globally in conf.d so php artisan serve child worker (php -S) inherits 512M uploads
RUN printf "file_uploads=On\nupload_max_filesize=512M\npost_max_size=512M\nmemory_limit=512M\nmax_execution_time=600\nmax_input_time=600\n" > /usr/local/etc/php/conf.d/99-pindo-uploads.ini

# Install Composer v2
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /var/www

# Copy repo content
COPY . /var/www/

# Handle both root context (where backend/ exists) and subfolder context
RUN if [ -f /var/www/backend/composer.json ]; then \
      cp -r /var/www/backend/* /var/www/ && rm -rf /var/www/backend /var/www/mobile; \
    fi

# Temporary minimal .env to satisfy framework requirements during build
RUN cp .env.example .env 2>/dev/null || touch .env

# Install composer packages with --ignore-platform-reqs for maximum compatibility
RUN composer install --no-interaction --prefer-dist --optimize-autoloader --no-dev --no-scripts --ignore-platform-reqs

# Storage directory initialization and permissions
RUN rm -rf /var/www/bootstrap/cache/*.php /var/www/.env* \
    && mkdir -p /var/www/storage/app/public \
    && mkdir -p /var/www/storage/framework/sessions \
    && mkdir -p /var/www/storage/framework/views \
    && mkdir -p /var/www/storage/framework/cache \
    && mkdir -p /var/www/bootstrap/cache \
    && chown -R www-data:www-data /var/www/storage /var/www/bootstrap/cache

ENV PORT=8080
EXPOSE 8080

# Robust production runtime startup: storage symlink, migrate, ProductionSeeder, background queue worker, upcoming session reminder dispatcher & subscription expiry loop, and serve
CMD ["sh", "-c", "rm -f /var/www/.env /var/www/.env.* /var/www/bootstrap/cache/*.php && mkdir -p /var/www/storage/app/public/recordings /var/www/storage/app/public/materials /var/www/storage/app/public/receipts /var/www/storage/framework/sessions /var/www/storage/framework/views /var/www/storage/framework/cache && php artisan package:discover --ansi && if [ -z \"$APP_KEY\" ]; then php artisan key:generate --force; fi && php artisan storage:link --force || true && php artisan migrate --force && php artisan db:seed --class=ProductionSeeder --force && php artisan pindo:expire-subscriptions || true && php artisan pindo:send-session-reminders || true && php artisan config:cache && php artisan route:cache && (while true; do php artisan queue:work --queue=media-processing,default --tries=3 --backoff=5 --sleep=3 --max-time=3600; sleep 3; done &) && (while true; do sleep 60; php artisan pindo:send-session-reminders >/dev/null 2>&1 || true; done &) && (while true; do sleep 3600; php artisan pindo:expire-subscriptions >/dev/null 2>&1 || true; done &) && php -d upload_max_filesize=512M -d post_max_size=512M -d memory_limit=512M -d max_execution_time=300 artisan serve --host=0.0.0.0 --port=${PORT:-8080}"]
