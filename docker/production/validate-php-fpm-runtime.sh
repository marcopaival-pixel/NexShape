#!/bin/sh
# NexShape — valida inicialização real do PHP-FPM (não só php-fpm -t).
set -eu

EP=/usr/local/bin/docker-entrypoint.sh
FCGI_PING=/usr/local/bin/nexshape-fcgi-ping.sh
APP_KEY_CHECK=/usr/local/bin/nexshape-validate-test-app-key.sh
OPCACHE_PROBE=/var/www/html/storage/framework/nexshape-opcache-probe.php

export NEXSHAPE_TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"
export APP_KEY="$NEXSHAPE_TEST_APP_KEY"
export DB_CONNECTION=sqlite
export RUN_MIGRATIONS=false
export OPTIMIZE_ON_START=false

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

if [ ! -x "$APP_KEY_CHECK" ]; then
    fail "missing $APP_KEY_CHECK"
fi
export NEXSHAPE_TEST_APP_KEY APP_KEY
"$APP_KEY_CHECK"

LOGGING_CONF=/usr/local/etc/php-fpm.d/zzz-nexshape-fpm-logging.conf
if [ ! -f "$LOGGING_CONF" ]; then
    fail "missing $LOGGING_CONF"
fi

if grep -v '^[[:space:]]*;' "$LOGGING_CONF" | grep -q '/proc/self/fd/2'; then
    fail "$LOGGING_CONF must not route logs via procfd stderr (open fails after gosu)"
fi

if [ ! -f "$OPCACHE_PROBE" ]; then
    fail "missing opcache probe $OPCACHE_PROBE"
fi

if ! php-fpm -i 2>/dev/null | grep -E '^opcache\.enable ' | grep -qi '=> On'; then
    fail "opcache.enable is not On in php-fpm -i (FPM SAPI)"
fi

cleanup() {
    if [ -n "${FPM_PID:-}" ] && kill -0 "$FPM_PID" 2>/dev/null; then
        kill "$FPM_PID" 2>/dev/null || true
        wait "$FPM_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT INT TERM

"$EP" php-fpm -F &
FPM_PID=$!

i=0
while [ "$i" -lt 30 ]; do
    if ! kill -0 "$FPM_PID" 2>/dev/null; then
        wait "$FPM_PID" || true
        fail "php-fpm exited before becoming ready (exit 78? pid=$FPM_PID)"
    fi
    if php -r 'exit(@fsockopen("127.0.0.1", 9000) ? 0 : 1);' 2>/dev/null; then
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 30 ] || fail "timeout waiting for php-fpm TCP :9000"

if [ -f storage/logs/php-fpm-error.log ] && grep -q 'failed to open error_log (/proc/self/fd/2)' storage/logs/php-fpm-error.log 2>/dev/null; then
    fail "Permission denied em /proc/self/fd/2 nos logs FPM"
fi

if ! "$FCGI_PING" 127.0.0.1 9000; then
    fail "FastCGI ping to php-fpm failed"
fi

if ! command -v cgi-fcgi >/dev/null 2>&1; then
    fail "cgi-fcgi required for FastCGI runtime validation"
fi

www_uid="$(id -u www-data)"
eff_uid=""
if [ -r "/proc/$FPM_PID/status" ]; then
    eff_uid="$(awk '/^Uid:/{print $2}' "/proc/$FPM_PID/status" 2>/dev/null || true)"
fi
[ -n "$eff_uid" ] || fail "cannot read php-fpm master uid from /proc/$FPM_PID"
[ "$eff_uid" = "$www_uid" ] || fail "php-fpm master uid=$eff_uid expected www-data=$www_uid"

worker_pid=""
for p in /proc/[0-9]*; do
    [ -r "$p/comm" ] || continue
    [ "$(cat "$p/comm" 2>/dev/null || true)" = "php-fpm" ] || continue
    cmdline="$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true)"
    case "$cmdline" in
        *"pool www"*|*"pool "*)
            worker_pid="${p#/proc/}"
            break
            ;;
    esac
done
if [ -n "$worker_pid" ] && [ -r "/proc/$worker_pid/status" ]; then
    wuid="$(awk '/^Uid:/{print $2}' "/proc/$worker_pid/status" 2>/dev/null || true)"
    [ "$wuid" = "$www_uid" ] || fail "php-fpm worker uid=${wuid:-?} expected $www_uid"
fi

for logfile in storage/logs/php-fpm-error.log storage/logs/php-fpm-access.log; do
    [ -f "$logfile" ] || fail "missing $logfile"
    [ -L "$logfile" ] && fail "$logfile must not be a symlink"
    perms="$(stat -c '%a' "$logfile")"
    [ "$perms" = "660" ] || fail "$logfile mode $perms expected 660"
    owner="$(stat -c '%u' "$logfile")"
    [ "$owner" = "$www_uid" ] || fail "$logfile owner uid $owner expected $www_uid"
    if ! gosu www-data sh -c "touch '${logfile}.nexshape-w' && rm -f '${logfile}.nexshape-w'"; then
        fail "www-data cannot write $logfile"
    fi
done

echo "OK: php-fpm runtime (root→gosu→www-data), :9000, FastCGI, OPcache FPM, logs 660 www-data"