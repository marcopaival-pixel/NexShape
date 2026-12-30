#!/bin/sh
# NexShape — valida inicialização real do PHP-FPM (não só php-fpm -t).
# Executado dentro da imagem no build e via docker run no host (validate-production-php-image.sh).
set -eu

EP=/usr/local/bin/docker-entrypoint.sh
FCGI_PING=/usr/local/bin/nexshape-php-fpm-fcgi-ping.php

export APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:dGVzdGtleXRlc3RrZXl0ZXN0a2V5dGVzdGU=}"
export DB_CONNECTION=sqlite
export RUN_MIGRATIONS=false
export OPTIMIZE_ON_START=false

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

LOGGING_CONF=/usr/local/etc/php-fpm.d/zzz-nexshape-fpm-logging.conf
if [ ! -f "$LOGGING_CONF" ]; then
    fail "missing $LOGGING_CONF"
fi

if grep -v '^[[:space:]]*;' "$LOGGING_CONF" | grep -q '/proc/self/fd/2'; then
    fail "$LOGGING_CONF must not route logs via procfd stderr (open fails after gosu)"
fi

# Detached semantics: entrypoint real em background, sem TTY, root → gosu → www-data → exec php-fpm.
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
        fail "php-fpm exited before becoming ready (expected exit 78 fix; pid=$FPM_PID)"
    fi
    if php -r 'exit(@fsockopen("127.0.0.1", 9000) ? 0 : 1);' 2>/dev/null; then
        break
    fi
    i=$((i + 1))
    sleep 1
done

if [ "$i" -ge 30 ]; then
    fail "timeout waiting for php-fpm TCP :9000"
fi

fcgi_ping_pong() {
    if command -v cgi-fcgi >/dev/null 2>&1; then
        out="$(SCRIPT_FILENAME=/ping SCRIPT_NAME=/ping REQUEST_URI=/ping REQUEST_METHOD=GET \
            QUERY_STRING= CONTENT_LENGTH= CONTENT_TYPE= \
            cgi-fcgi -bind -connect 127.0.0.1:9000 2>/dev/null || true)"
        echo "$out" | grep -qi pong
        return $?
    fi
    php "$FCGI_PING" 127.0.0.1 9000
}

if ! fcgi_ping_pong; then
    fail "FastCGI ping to php-fpm failed"
fi

www_uid="$(id -u www-data)"
eff_uid=""
if [ -r "/proc/$FPM_PID/status" ]; then
    eff_uid="$(awk '/^Uid:/{print $2}' "/proc/$FPM_PID/status" 2>/dev/null || true)"
fi
if [ -z "$eff_uid" ]; then
    for p in $(pgrep -x php-fpm 2>/dev/null || true); do
        if [ -r "/proc/$p/status" ]; then
            eff_uid="$(awk '/^Uid:/{print $2}' "/proc/$p/status" 2>/dev/null || true)"
            break
        fi
    done
fi
if [ "$eff_uid" != "$www_uid" ]; then
    fail "php-fpm effective uid is '${eff_uid:-unknown}', expected www-data ($www_uid)"
fi

for logfile in storage/logs/php-fpm-error.log storage/logs/php-fpm-access.log; do
    if [ ! -f "$logfile" ]; then
        fail "missing log file $logfile after FPM start"
    fi
    if ! test -w "$logfile"; then
        fail "$logfile not writable by current user (uid=$(id -u))"
    fi
done

if ! php -r 'echo ini_get("opcache.enable");' | grep -q '^1$'; then
    echo "WARN: opcache.enable CLI is not 1 (FPM pool may still enable OPcache)" >&2
fi

echo "OK: php-fpm runtime start (root→gosu→www-data), :9000, FastCGI ping, file logs writable"