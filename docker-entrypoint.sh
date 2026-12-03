#!/bin/sh
set -e

APP_DIR=/var/www/html
cd "$APP_DIR"

# Ensure writable directories exist (storage is a named volume in Compose).
mkdir -p \
    storage/app/public \
    storage/framework/cache/data \
    storage/framework/sessions \
    storage/framework/views \
    storage/logs \
    bootstrap/cache

# Create the public disk symlink: storage/app/public -> public/storage
php artisan storage:link --force >/dev/null 2>&1 || php artisan storage:link >/dev/null 2>&1 || true

role="${1:-app}"
if [ "$#" -gt 0 ]; then
    shift
fi

prepare_permissions() {
    chown -R www-data:www-data storage bootstrap/cache public 2>/dev/null || true
    chmod -R u+rwX,g+rwX storage bootstrap/cache 2>/dev/null || true
}

sync_public_assets() {
    # public is a shared volume, so it keeps the assets from the first image.
    # Refresh it from the copy baked into the image on every boot.
    if [ -d /opt/public-src ]; then
        rm -rf public/build
        cp -a /opt/public-src/. public/
    fi
}

case "$role" in
    app)
        sync_public_assets
        prepare_permissions
        # Drop stale caches, run migrations once on boot, then rebuild caches.
        # cache:clear can fail on a fresh DB before the cache table exists.
        php artisan optimize:clear || true
        php artisan migrate --force --no-interaction
        php artisan optimize
        prepare_permissions
        exec php-fpm
        ;;
    queue)
        prepare_permissions
        exec php artisan queue:work --sleep=3 --tries=3 --max-time=3600 --no-interaction
        ;;
    scheduler)
        prepare_permissions
        exec php artisan schedule:work --no-interaction
        ;;
    migrate)
        prepare_permissions
        php artisan optimize:clear || true
        php artisan migrate --force --no-interaction
        ;;
    *)
        # Unknown role: run it as a plain command.
        exec "$role" "$@"
        ;;
esac
