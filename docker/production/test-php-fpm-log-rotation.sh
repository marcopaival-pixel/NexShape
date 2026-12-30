#!/usr/bin/env bash
# Testa rotação de logs PHP-FPM (ambiente descartável, sem DB).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${1:?image ref required}"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"

work="$(mktemp -d)"
trap 'docker rm -f "$cid" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

cid="$(docker run -d --platform linux/amd64 --init \
    -e APP_KEY="$TEST_APP_KEY" \
    -e DB_CONNECTION=sqlite \
    -e RUN_MIGRATIONS=false \
    -e OPTIMIZE_ON_START=false \
    -e PHP_FPM_LOG_MAX_BYTES=1024 \
    -e PHP_FPM_LOG_RETAIN=3 \
    -e PHP_FPM_LOG_COMPRESS=1 \
    "$IMAGE" php-fpm -F)"
sleep 10

docker exec "$cid" sh -c 'for i in $(seq 1 80); do echo "rotate-test-line-$i-$(date +%s)" >> storage/logs/php-fpm-access.log; done'

docker exec "$cid" /usr/local/bin/nexshape-rotate-php-fpm-logs.sh

docker exec "$cid" sh -c 'test -f storage/logs/php-fpm-access.log.1.gz || test -f storage/logs/php-fpm-access.log.1'
docker exec "$cid" sh -c 'test -s storage/logs/php-fpm-access.log'
docker exec "$cid" sh -c 'stat -c "%a %U" storage/logs/php-fpm-access.log | grep -E "^660 www-data"'
docker exec "$cid" /usr/local/bin/nexshape-fcgi-ping.sh 127.0.0.1 9000

echo "OK: php-fpm log rotation on $IMAGE"