# The fpm image also contains the command line PHP used by the workers.
FROM php:8.4-fpm-alpine

# Use official trusted extension installer to guarantee clean Alpine compilation
COPY --from=mlocati/php-extension-installer /usr/bin/install-php-extensions /usr/local/bin/
RUN install-php-extensions pdo_pgsql redis bcmath opcache zip pcntl intl

# Install system utilities
RUN apk add --no-cache git curl unzip bash nginx su-exec

# PHP limits for the web processes and the workers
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

# Web server settings, and compressed copies of the web app so that nginx never compresses them again
RUN cp /var/www/docker/web/php.ini /usr/local/etc/php/conf.d/98-pindo.ini \
    && rm -f /usr/local/etc/php-fpm.d/*.conf \
    && find /var/www/public -type f \( -name '*.js' -o -name '*.css' -o -name '*.wasm' -o -name '*.json' -o -name '*.ttf' -o -name '*.otf' -o -name '*.svg' -o -name '*.bin' \) -size +1k -exec gzip -9 -k -f {} +

# Production entrypoint: fail-fast migrations, background workers, nginx + php-fpm.
# See backend/docker/start.sh (normalize CRLF in case the repo was checked out on Windows).
RUN sed -i 's/\r$//' /var/www/docker/start.sh /var/www/docker/web/* && chmod +x /var/www/docker/start.sh

CMD ["sh", "/var/www/docker/start.sh"]
