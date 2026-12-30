#!/usr/bin/env bash
# Regressão exit 78: PHP-FPM deve subir detached sem TTY com entrypoint real.
# Uso: test-php-fpm-exit78-regression.sh <image-ref>
set -euo pipefail

IMAGE="${1:?image ref required}"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"

cid="$(docker run -d --platform linux/amd64 --init \
    -e APP_KEY="$TEST_APP_KEY" \
    -e DB_CONNECTION=sqlite \
    -e RUN_MIGRATIONS=false \
    -e OPTIMIZE_ON_START=false \
    "$IMAGE" php-fpm -F)"
trap 'docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT

sleep 12
status="$(docker inspect "$cid" --format '{{.State.Status}}')"
exit_code="$(docker inspect "$cid" --format '{{.State.ExitCode}}')"
if [ "$status" != "running" ] || [ "$exit_code" != "0" ]; then
    docker logs "$cid" >&2 || true
    echo "FATAL: php-fpm not running (status=$status exit=$exit_code)" >&2
    exit 1
fi

if docker logs "$cid" 2>&1 | grep -q 'failed to open error_log (/proc/self/fd/2)'; then
    echo "FATAL: Permission denied on /proc/self/fd/2 still present" >&2
    exit 1
fi

docker exec "$cid" php -r 'exit(@fsockopen("127.0.0.1",9000)?0:1);'

echo "OK: $IMAGE php-fpm detached regression (no exit 78)"