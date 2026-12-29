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

echo "OK: $IMAGE validated as linux/amd64 (host + in-image gates)"