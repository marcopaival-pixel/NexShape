#!/bin/sh
# FastCGI ping (/ping → pong). Prefere cgi-fcgi; fallback ao cliente PHP embutido.
set -eu

host="${1:-127.0.0.1}"
port="${2:-9000}"

if command -v cgi-fcgi >/dev/null 2>&1; then
    out="$(SCRIPT_FILENAME=/ping SCRIPT_NAME=/ping REQUEST_URI=/ping REQUEST_METHOD=GET \
        QUERY_STRING= CONTENT_LENGTH= CONTENT_TYPE= \
        cgi-fcgi -bind -connect "${host}:${port}" 2>/dev/null || true)"
    printf '%s\n' "$out" | grep -qi pong
    exit $?
fi

exec php /usr/local/bin/nexshape-php-fpm-fcgi-ping.php "$host" "$port"