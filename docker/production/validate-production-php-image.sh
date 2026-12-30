#!/usr/bin/env bash
# Valida imagem PHP já construída (CI / VPS). Uso: validate-production-php-image.sh <image-ref>
set -euo pipefail

IMAGE="${1:?image ref required}"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

PLATFORM="$(docker image inspect "$IMAGE" --format '{{.Os}}/{{.Architecture}}')"
if [ "$PLATFORM" != "linux/amd64" ]; then
    fail "image platform is $PLATFORM, expected linux/amd64"
fi

IMAGE_ID="$(docker image inspect "$IMAGE" --format '{{.Id}}')"
IMAGE_DIGEST="$(docker image inspect "$IMAGE" --format '{{index .RepoDigests 0}}' 2>/dev/null || true)"
echo "Inspect: $IMAGE id=$IMAGE_ID digest=${IMAGE_DIGEST:-<local-only>}"

if ! docker run --rm --platform linux/amd64 --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$IMAGE"; then
    fail "nexshape-validate-build-arch.sh failed inside $IMAGE"
fi

if ! docker run --rm --platform linux/amd64 --entrypoint /usr/local/bin/nexshape-validate-entrypoint-permissions.sh "$IMAGE"; then
    fail "nexshape-validate-entrypoint-permissions.sh failed inside $IMAGE"
fi

if ! docker run --rm --platform linux/amd64 -e NEXSHAPE_TEST_APP_KEY="$TEST_APP_KEY" -e APP_KEY="$TEST_APP_KEY" \
    --entrypoint /usr/local/bin/nexshape-validate-test-app-key.sh "$IMAGE"; then
    fail "nexshape-validate-test-app-key.sh failed"
fi

if ! docker run --rm --platform linux/amd64 --entrypoint php "$IMAGE" artisan --version; then
    fail "php artisan --version failed — Laravel CLI not functional"
fi

if ! docker run --rm --platform linux/amd64 -e NEXSHAPE_TEST_APP_KEY="$TEST_APP_KEY" -e APP_KEY="$TEST_APP_KEY" \
    --entrypoint /usr/local/bin/nexshape-validate-php-fpm-runtime.sh "$IMAGE"; then
    fail "nexshape-validate-php-fpm-runtime.sh failed (php-fpm real start / FastCGI)"
fi

echo "==> host: detached docker run (no -t), real ENTRYPOINT, exit 78 regression"
cid="$(docker run -d --platform linux/amd64 --init \
    -e APP_KEY="$TEST_APP_KEY" \
    -e DB_CONNECTION=sqlite \
    -e RUN_MIGRATIONS=false \
    -e OPTIMIZE_ON_START=false \
    "$IMAGE" php-fpm -F)"
trap 'docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT
sleep 12
exit_code="$(docker inspect "$cid" --format '{{.State.ExitCode}}' 2>/dev/null || echo 99)"
status="$(docker inspect "$cid" --format '{{.State.Status}}' 2>/dev/null || echo unknown)"
if [ "$status" != "running" ]; then
    docker logs "$cid" 2>&1 | tail -40 >&2 || true
    fail "container not running after 12s (status=$status exit=$exit_code, expected php-fpm up — exit 78?)"
fi
if [ "$exit_code" != "0" ]; then
    fail "unexpected ExitCode=$exit_code while status=$status"
fi
if docker logs "$cid" 2>&1 | grep -q 'failed to open error_log (/proc/self/fd/2)'; then
    fail "Permission denied /proc/self/fd/2 in container logs"
fi
if ! docker exec "$cid" php -r 'exit(@fsockopen("127.0.0.1", 9000) ? 0 : 1);'; then
    fail "php-fpm :9000 not accepting inside detached container"
fi
if ! docker exec "$cid" /usr/local/bin/nexshape-fcgi-ping.sh 127.0.0.1 9000; then
    fail "FastCGI ping failed inside detached container"
fi
if ! docker exec "$cid" sh -c 'perms=$(stat -c "%a" storage/logs/php-fpm-error.log); [ "$perms" = "660" ]'; then
    fail "php-fpm-error.log permissions not 660"
fi
if ! docker exec "$cid" gosu www-data sh -c 'touch storage/logs/.nexshape-detached-write && rm -f storage/logs/.nexshape-detached-write'; then
    fail "www-data cannot write storage/logs in detached container"
fi
docker rm -f "$cid" >/dev/null
trap - EXIT

if ! bash "$(dirname "$0")/test-php-fpm-log-rotation.sh" "$IMAGE"; then
    fail "test-php-fpm-log-rotation.sh failed"
fi

echo "OK: $IMAGE validated as linux/amd64 (host + in-image gates + php-fpm runtime + log rotation)"