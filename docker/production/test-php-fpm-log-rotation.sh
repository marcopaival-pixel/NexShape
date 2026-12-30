#!/usr/bin/env bash
# Testa rotação de logs PHP-FPM (ambiente descartável, sem DB).
set -euo pipefail

IMAGE="${1:?image ref required}"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"

fail() {
    echo "FATAL: $*" >&2
    if [ -n "${cid:-}" ]; then
        docker logs "$cid" 2>&1 | tail -20 >&2 || true
        docker exec "$cid" ls -la /var/www/html/storage/logs/ 2>&1 >&2 || true
    fi
    exit 1
}

cid="$(docker run -d --platform linux/amd64 --init \
    -e APP_KEY="$TEST_APP_KEY" \
    -e DB_CONNECTION=sqlite \
    -e RUN_MIGRATIONS=false \
    -e OPTIMIZE_ON_START=false \
    -e PHP_FPM_LOG_MAX_BYTES=512 \
    -e PHP_FPM_LOG_RETAIN=3 \
    -e PHP_FPM_LOG_COMPRESS=1 \
    "$IMAGE" php-fpm -F)"
trap 'docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT

sleep 12
docker exec "$cid" sh -c 'for i in $(seq 1 200); do echo "rotate-test-line-$i-$(date +%s)" >> storage/logs/php-fpm-access.log; done'

if ! docker exec "$cid" /usr/local/bin/nexshape-rotate-php-fpm-logs.sh; then
    fail "nexshape-rotate-php-fpm-logs.sh exited non-zero"
fi

if ! docker exec "$cid" sh -c 'test -f storage/logs/php-fpm-access.log.1.gz || test -f storage/logs/php-fpm-access.log.1'; then
    fail "rotated file php-fpm-access.log.1(.gz) missing"
fi
if ! docker exec "$cid" sh -c 'test -f storage/logs/php-fpm-access.log && test -w storage/logs/php-fpm-access.log'; then
    fail "php-fpm-access.log missing or not writable after rotation"
fi
if ! docker exec "$cid" sh -c 'p=$(stat -c "%a %U" storage/logs/php-fpm-access.log); echo "$p" | grep -E "^660 (www-data|nginx)"'; then
    fail "php-fpm-access.log permissions/owner unexpected"
fi
sleep 2
if ! docker exec "$cid" php -r 'exit(@fsockopen("127.0.0.1",9000)?0:1);'; then
    fail ":9000 not open after log rotation"
fi
if ! docker exec "$cid" /usr/local/bin/nexshape-fcgi-ping.sh 127.0.0.1 9000; then
    fail "FastCGI ping after log rotation failed"
fi

echo "OK: php-fpm log rotation on $IMAGE"