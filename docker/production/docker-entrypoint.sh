#!/bin/sh
set -eu

cd /var/www/html

WWW_DATA_USER=www-data

run_as_app_user() {
    if [ "$(id -u)" = "0" ]; then
        exec gosu "${WWW_DATA_USER}" "$@"
    fi
    exec "$@"
}

fix_volume_permissions() {
    if [ "$(id -u)" != "0" ]; then
        return 0
    fi
    ensure_runtime_directories
    for dir in storage bootstrap/cache; do
        if [ ! -d "$dir" ]; then
            echo "ERRO: diretório ausente após bootstrap: ${dir}" >&2
            exit 1
        fi
        if ! chown -R "${WWW_DATA_USER}:${WWW_DATA_USER}" "$dir"; then
            echo "ERRO: chown falhou em ${dir} (volume montado com dono/permissões incompatíveis?)" >&2
            exit 1
        fi
        if ! find "$dir" -type d -exec chmod 775 {} +; then
            echo "ERRO: chmod de diretórios falhou em ${dir}" >&2
            exit 1
        fi
        find "$dir" -type f -exec chmod 664 {} + 2>/dev/null || true
    done
}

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

require_app_key() {
    if [ -z "${APP_KEY:-}" ]; then
        echo "ERRO: APP_KEY não definida. Cadastre no Coolify (não rode key:generate se já existem dados)." >&2
        exit 1
    fi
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

ensure_php_fpm_log_files() {
    for f in storage/logs/php-fpm-error.log storage/logs/php-fpm-access.log; do
        if [ ! -f "$f" ]; then
            umask 007
            : >"$f"
        fi
        chmod 660 "$f" 2>/dev/null || true
    done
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
        echo "Otimizando caches Laravel (config/route/view)..."
        php artisan config:cache --no-interaction
        php artisan route:cache --no-interaction
        php artisan view:cache --no-interaction
        php artisan event:cache --no-interaction 2>/dev/null || true
    elif [ -f bootstrap/cache/config.php ]; then
        echo "Usando bootstrap/cache partilhado (OPTIMIZE_ON_START=false)."
    else
        echo "Aviso: sem config:cache; workers dependem de variáveis de ambiente em tempo de execução." >&2
    fi
}

# Root: ajusta permissões e reexecuta como www-data
if [ "$(id -u)" = "0" ] && [ "${1:-}" != "gosu-inner" ]; then
    fix_volume_permissions
    run_as_app_user "$0" gosu-inner "$@"
fi

# Descarta marcador interno
if [ "${1:-}" = "gosu-inner" ]; then
    shift
fi

ensure_runtime_directories
require_app_key
wait_for_database

# Apenas PHP-FPM gera caches; queue/scheduler usam volume bootstrap/cache partilhado.
if [ "${1:-}" = "php-fpm" ]; then
    ensure_php_fpm_log_files
    bootstrap_app
fi

worker_heartbeat_loop() {
    role="$1"
    interval="${WORKER_HEARTBEAT_INTERVAL:-30}"
    (
        while true; do
            php artisan "nexshape:worker-heartbeat" "$role" --no-interaction 2>/dev/null || true
            sleep "$interval"
        done
    ) &
}

case "${1:-}:${2:-}:${3:-}" in
    php:artisan:queue:work)
        worker_heartbeat_loop queue
        ;;
    php:artisan:schedule:work)
        worker_heartbeat_loop scheduler
        ;;
    php:artisan:reverb:start)
        worker_heartbeat_loop reverb
        ;;
esac

exec "$@"