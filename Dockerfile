# syntax=docker/dockerfile:1

########################################################################
# Vendor — install PHP dependencies with Composer
########################################################################
FROM composer:2 AS vendor

WORKDIR /app

COPY composer.json composer.lock ./

RUN composer install \
    --no-dev \
    --no-interaction \
    --no-progress \
    --prefer-dist \
    --optimize-autoloader \
    --no-scripts

########################################################################
# Frontend — build Vite / Tailwind assets
########################################################################
FROM node:22-alpine AS frontend

WORKDIR /app

COPY package.json package-lock.json .npmrc ./

RUN npm ci --no-audit --no-fund

COPY . .

RUN npm run build

########################################################################
# Runtime — production PHP-FPM image
########################################################################
FROM php:8.5-fpm-alpine AS app

RUN set -eux; \
    apk add --no-cache oniguruma; \
    apk add --no-cache --virtual .php-build-deps $PHPIZE_DEPS oniguruma-dev; \
    docker-php-ext-install -j"$(nproc)" \
        pdo_mysql \
        mbstring \
        bcmath \
        opcache \
        pcntl; \
    apk del .php-build-deps; \
    { \
        echo 'expose_php=Off'; \
        echo 'memory_limit=256M'; \
        echo 'max_execution_time=60'; \
        echo 'upload_max_filesize=20M'; \
        echo 'post_max_size=24M'; \
        echo 'realpath_cache_size=4M'; \
        echo 'realpath_cache_ttl=600'; \
    } > /usr/local/etc/php/conf.d/99-app.ini; \
    { \
        echo 'opcache.enable=1'; \
        echo 'opcache.enable_cli=0'; \
        echo 'opcache.memory_consumption=128'; \
        echo 'opcache.interned_strings_buffer=16'; \
        echo 'opcache.max_accelerated_files=10000'; \
        echo 'opcache.validate_timestamps=0'; \
        echo 'opcache.save_comments=1'; \
    } > /usr/local/etc/php/conf.d/99-opcache.ini

WORKDIR /var/www/html

COPY --chown=www-data:www-data . .
COPY --chown=www-data:www-data --from=vendor /app/vendor ./vendor
COPY --chown=www-data:www-data --from=frontend /app/public/build ./public/build

RUN set -eux; \
    mkdir -p \
        storage/app/public \
        storage/framework/cache/data \
        storage/framework/sessions \
        storage/framework/views \
        storage/logs \
        bootstrap/cache; \
    php artisan package:discover --ansi; \
    php artisan vendor:publish --tag=laravel-assets --ansi --force; \
    chown -R www-data:www-data storage bootstrap/cache public; \
    chmod -R u+rwX,g+rwX storage bootstrap/cache

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

EXPOSE 9000

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["app"]
