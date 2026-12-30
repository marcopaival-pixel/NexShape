#!/bin/sh
# Rotação de logs PHP-FPM em storage (Alpine/Debian, sem logrotate/cron).
# Após rotação envia SIGUSR1 ao master FPM para reabrir os ficheiros.
set -eu

LOG_DIR="${NEXSHAPE_PHP_FPM_LOG_DIR:-/var/www/html/storage/logs}"
MAX_BYTES="${PHP_FPM_LOG_MAX_BYTES:-10485760}"
RETAIN="${PHP_FPM_LOG_RETAIN:-5}"
COMPRESS="${PHP_FPM_LOG_COMPRESS:-1}"

WWW_DATA_USER=www-data

die() {
    echo "ERRO nexshape-rotate-php-fpm-logs: $*" >&2
    exit 1
}

fpm_master_pid() {
    if [ -n "${PHP_FPM_MASTER_PID:-}" ] && kill -0 "$PHP_FPM_MASTER_PID" 2>/dev/null; then
        echo "$PHP_FPM_MASTER_PID"
        return 0
    fi
    for p in /proc/[0-9]*; do
        [ -r "$p/comm" ] || continue
        comm="$(cat "$p/comm" 2>/dev/null || true)"
        [ "$comm" = "php-fpm" ] || continue
        cmdline="$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true)"
        case "$cmdline" in
            *"master process"*|*"php-fpm -F"*|*"php-fpm: master"*)
                echo "${p#/proc/}"
                return 0
                ;;
        esac
    done
    return 1
}

reopen_fpm_logs() {
    pid="$(fpm_master_pid || true)"
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill -USR1 "$pid" 2>/dev/null || true
    fi
}

rotate_file() {
    base="$1"
    [ -f "$base" ] || return 0
    [ -L "$base" ] && die "$base é symlink — recusado por segurança"
    [ ! -f "$base" ] && return 0

    size="$(stat -c '%s' "$base" 2>/dev/null || echo 0)"
    [ "$size" -lt "$MAX_BYTES" ] && return 0

    i="$RETAIN"
    while [ "$i" -ge 1 ]; do
        if [ -f "${base}.${i}" ]; then
            if [ "$i" -eq "$RETAIN" ]; then
                rm -f "${base}.${i}" "${base}.${i}.gz" 2>/dev/null || true
            else
                next=$((i + 1))
                mv -f "${base}.${i}" "${base}.${next}" 2>/dev/null || true
                if [ -f "${base}.${i}.gz" ]; then
                    mv -f "${base}.${i}.gz" "${base}.${next}.gz" 2>/dev/null || true
                fi
            fi
        fi
        i=$((i - 1))
    done

    mv -f "$base" "${base}.1" || die "mv falhou em $base"

    if [ "$COMPRESS" = "1" ] || [ "$COMPRESS" = "true" ]; then
        if command -v gzip >/dev/null 2>&1; then
            gzip -9 -f "${base}.1" 2>/dev/null || true
        fi
    fi

    old_umask="$(umask)"
    umask 007
    : >"$base"
    umask "$old_umask"

    chmod 660 "$base" || die "chmod 660 falhou em $base"
    if [ "$(id -u)" = "0" ]; then
        chown "${WWW_DATA_USER}:${WWW_DATA_USER}" "$base" || die "chown falhou em $base"
        if [ -f "${base}.1.gz" ]; then
            chown "${WWW_DATA_USER}:${WWW_DATA_USER}" "${base}.1.gz" 2>/dev/null || true
        elif [ -f "${base}.1" ]; then
            chown "${WWW_DATA_USER}:${WWW_DATA_USER}" "${base}.1" 2>/dev/null || true
        fi
    fi
}

for name in php-fpm-error.log php-fpm-access.log; do
    rotate_file "${LOG_DIR}/${name}"
done

reopen_fpm_logs
exit 0