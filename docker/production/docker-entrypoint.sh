#!/bin/sh
set -eu

cd /var/www/html

ensure_runtime_directories() {
    mkdir -p \
        storage/app/public \
        storage/framework/cache/data \
        storage/framework/sessions \
        storage/framework/views \
        storage/framework/testing \
        storage/logs \
        bootstrap/cache
}

wait_for_database() {
    if [ "${DB_CONNECTION:-mysql}" != "mysql" ]; then
        return 0
    fi
    host="${DB_HOST:-mysql}"
    port="${DB_PORT:-3306}"
    echo "Aguardando MySQL em ${host}:${port}..."
    i=0
    while [ "$i" -lt 60 ]; do
        if php -r "new PDO('mysql:host=${host};port=${port}', getenv('DB_USERNAME') ?: 'root', getenv('DB_PASSWORD') ?: '');" 2>/dev/null; then
            echo "MySQL disponível."
            return 0
        fi
        i=$((i + 1))
        sleep 2
    done
    echo "ERRO: timeout aguardando MySQL." >&2
    exit 1
}

bootstrap_app() {
    if [ ! -L public/storage ] && [ ! -e public/storage ]; then
        php artisan storage:link --no-interaction 2>/dev/null || true
    fi

    if [ "${RUN_MIGRATIONS:-false}" = "true" ]; then
        echo "Executando migrations (RUN_MIGRATIONS=true)..."
        php artisan migrate --force --no-interaction
    fi

    if [ "${OPTIMIZE_ON_START:-true}" = "true" ]; then
        php artisan config:cache --no-interaction
        php artisan route:cache --no-interaction
        php artisan view:cache --no-interaction
        php artisan event:cache --no-interaction 2>/dev/null || true
    fi
}

ensure_runtime_directories
wait_for_database

# FPM e CLI compartilham bootstrap na subida
if [ "${1:-}" = "php-fpm" ] || [ "${1:-}" = "php" ]; then
    bootstrap_app
fi

exec "$@"