#!/bin/sh
set -eu

cd /var/www/html

WWW_DATA_USER=www-data
PHP_FPM_ERROR_LOG=storage/logs/php-fpm-error.log
PHP_FPM_ACCESS_LOG=storage/logs/php-fpm-access.log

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
    www_uid="$(id -u "${WWW_DATA_USER}")"
    www_gid="$(id -g "${WWW_DATA_USER}")"

    for f in "$PHP_FPM_ERROR_LOG" "$PHP_FPM_ACCESS_LOG"; do
        if [ -L "$f" ]; then
            echo "ERRO: ${f} é symlink inesperado — recusado" >&2
            exit 1
        fi
        if [ -e "$f" ] && [ ! -f "$f" ]; then
            echo "ERRO: ${f} existe mas não é ficheiro regular" >&2
            exit 1
        fi

        if [ ! -f "$f" ]; then
            old_umask="$(umask)"
            umask 007
            touch "$f"
            umask "$old_umask"
        fi

        if ! chmod 660 "$f"; then
            echo "ERRO: chmod 660 falhou em ${f} (uid=$(id -u))" >&2
            exit 1
        fi

        owner_uid="$(stat -c '%u' "$f")"
        owner_gid="$(stat -c '%g' "$f")"
        if [ "$owner_uid" != "$www_uid" ] || [ "$owner_gid" != "$www_gid" ]; then
            if [ "$(id -u)" = "0" ]; then
                if ! chown "${WWW_DATA_USER}:${WWW_DATA_USER}" "$f"; then
                    echo "ERRO: chown ${WWW_DATA_USER} falhou em ${f}" >&2
                    exit 1
                fi
            else
                echo "ERRO: ${f} owner ${owner_uid}:${owner_gid}, esperado ${www_uid}:${www_gid}" >&2
                exit 1
            fi
        fi

        perms="$(stat -c '%a' "$f")"
        if [ "$perms" != "660" ]; then
            echo "ERRO: ${f} mode ${perms}, esperado 660" >&2
            exit 1
        fi

        if [ "$(id -u)" = "$www_uid" ]; then
            if ! sh -c ": >>'${f}' && touch '${f}.nexshape-write-test' && rm -f '${f}.nexshape-write-test'"; then
                echo "ERRO: escrita falhou em ${f} (uid=www-data)" >&2
                exit 1
            fi
        elif ! gosu "${WWW_DATA_USER}" sh -c ": >>'${f}' && touch '${f}.nexshape-write-test' && rm -f '${f}.nexshape-write-test'"; then
            echo "ERRO: www-data não consegue escrever em ${f}" >&2
            exit 1
        fi
    done
}

php_fpm_logrotate_loop() {
  interval="${PHP_FPM_LOGROTATE_INTERVAL_SEC:-3600}"
  (
      while true; do
          sleep "$interval"
          if command -v nexshape-rotate-php-fpm-logs.sh >/dev/null 2>&1; then
              nexshape-rotate-php-fpm-logs.sh || echo "Aviso: nexshape-rotate-php-fpm-logs falhou (continua)" >&2
          fi
      done
  ) &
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
    php_fpm_logrotate_loop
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
    NEXSHAPE_HEARTBEAT_PID=$!
}

stop_worker_heartbeat() {
    if [ -n "${NEXSHAPE_HEARTBEAT_PID:-}" ]; then
        kill "${NEXSHAPE_HEARTBEAT_PID}" 2>/dev/null || true
        wait "${NEXSHAPE_HEARTBEAT_PID}" 2>/dev/null || true
        NEXSHAPE_HEARTBEAT_PID=""
    fi
}

NEXSHAPE_LONG_LIVED_WORKER=0
case "${1:-}:${2:-}:${3:-}" in
    php:artisan:queue:work)
        worker_heartbeat_loop queue
        NEXSHAPE_LONG_LIVED_WORKER=1
        ;;
    php:artisan:schedule:work)
        worker_heartbeat_loop scheduler
        NEXSHAPE_LONG_LIVED_WORKER=1
        ;;
    php:artisan:reverb:start)
        worker_heartbeat_loop reverb
        NEXSHAPE_LONG_LIVED_WORKER=1
        ;;
    php:artisan:pulse:work)
        worker_heartbeat_loop pulse
        NEXSHAPE_LONG_LIVED_WORKER=1
        ;;
esac

if [ "$NEXSHAPE_LONG_LIVED_WORKER" -eq 1 ]; then
    trap 'stop_worker_heartbeat; exit 143' TERM INT
    set +e
    "$@"
    code=$?
    set -e
    stop_worker_heartbeat
    exit "$code"
fi

exec "$@"