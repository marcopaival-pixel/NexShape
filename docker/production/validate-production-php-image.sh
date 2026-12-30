#!/usr/bin/env bash
# Valida imagem PHP já construída (CI / VPS). Uso: validate-production-php-image.sh <image-ref>
set -euo pipefail

IMAGE="${1:?image ref required}"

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

# In-image gate (same script baked into php-runtime).
if ! docker run --rm --platform linux/amd64 --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$IMAGE"; then
    fail "nexshape-validate-build-arch.sh failed inside $IMAGE"
fi

if ! docker run --rm --platform linux/amd64 --entrypoint /usr/local/bin/nexshape-validate-entrypoint-permissions.sh "$IMAGE"; then
    fail "nexshape-validate-entrypoint-permissions.sh failed inside $IMAGE"
fi

if ! docker run --rm --platform linux/amd64 --entrypoint php "$IMAGE" artisan --version; then
    fail "php artisan --version failed — Laravel CLI not functional"
fi

if ! docker run --rm --platform linux/amd64 --entrypoint /usr/local/bin/nexshape-validate-php-fpm-runtime.sh "$IMAGE"; then
    fail "nexshape-validate-php-fpm-runtime.sh failed (php-fpm real start / FastCGI)"
fi

echo "==> host: detached docker run (no -t), real ENTRYPOINT, exit 78 regression"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:dGVzdGtleXRlc3RrZXl0ZXN0a2V5dGVzdGU=}"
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
if ! docker exec "$cid" php -r 'exit(@fsockopen("127.0.0.1", 9000) ? 0 : 1);'; then
    fail "php-fpm :9000 not accepting inside detached container"
fi
fcgi_ok=0
if docker exec "$cid" php /usr/local/bin/nexshape-php-fpm-fcgi-ping.php 127.0.0.1 9000 2>/dev/null; then
    fcgi_ok=1
elif docker run --rm --platform linux/amd64 --network "container:${cid}" alpine:3.21 \
    sh -c 'apk add --no-cache fcgi >/dev/null 2>&1 && SCRIPT_FILENAME=/ping SCRIPT_NAME=/ping REQUEST_URI=/ping REQUEST_METHOD=GET QUERY_STRING= CONTENT_LENGTH= CONTENT_TYPE= cgi-fcgi -bind -connect 127.0.0.1:9000' \
    2>/dev/null | grep -qi pong; then
    fcgi_ok=1
fi
if [ "$fcgi_ok" -ne 1 ]; then
    fail "FastCGI ping failed inside detached container"
fi
docker rm -f "$cid" >/dev/null
trap - EXIT

echo "OK: $IMAGE validated as linux/amd64 (host + in-image gates + php-fpm runtime)"