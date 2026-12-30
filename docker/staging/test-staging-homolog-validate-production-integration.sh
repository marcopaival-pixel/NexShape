#!/usr/bin/env bash
# Integração: imagens finais PHP Alpine + Nginx Alpine dos Dockerfiles de produção.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VALIDATE="${ROOT}/docker/staging/validate-staging-homolog-build.sh"
PHP_TAG="nexshape-homolog-validate-php:production-dockerfile-ci"
WEB_TAG="nexshape-homolog-validate-web:production-dockerfile-ci"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: docker ausente (integração homolog validate produção)" >&2
    exit 0
fi

if ! docker info >/dev/null 2>&1; then
    echo "SKIP: docker daemon indisponível" >&2
    exit 0
fi

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:-ci_homolog_reverb_public_key}"
VITE_REVERB_HOST="${VITE_REVERB_HOST:-$HOMOLOG_HOST}"
VITE_REVERB_PORT="${VITE_REVERB_PORT:-443}"
VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME:-https}"

COMMON_VITE=(
    --build-arg "VITE_BROADCAST_CONNECTION=reverb"
    --build-arg "VITE_REVERB_APP_KEY=${VITE_REVERB_APP_KEY}"
    --build-arg "VITE_REVERB_HOST=${VITE_REVERB_HOST}"
    --build-arg "VITE_REVERB_PORT=${VITE_REVERB_PORT}"
    --build-arg "VITE_REVERB_SCHEME=${VITE_REVERB_SCHEME}"
)

echo "==> build PHP Alpine (Dockerfile.php-alpine, target php-runtime)"
docker build -f "${ROOT}/docker/production/Dockerfile.php-alpine" \
    --target php-runtime \
    --build-arg "NEXSHAPE_BUILD_VERSION=homolog-validate-ci" \
    "${COMMON_VITE[@]}" \
    -t "${PHP_TAG}" \
    "${ROOT}"

echo "==> build Web Nginx Alpine (Dockerfile, target nginx-runtime)"
docker build -f "${ROOT}/docker/production/Dockerfile" \
    --target nginx-runtime \
    --build-arg "NEXSHAPE_BUILD_VERSION=homolog-validate-ci" \
    "${COMMON_VITE[@]}" \
    -t "${WEB_TAG}" \
    "${ROOT}"

export NEXSHAPE_HOMOLOG_HOST="$HOMOLOG_HOST"
export VITE_REVERB_HOST
export VITE_REVERB_PORT
export VITE_REVERB_SCHEME
export VITE_REVERB_APP_KEY

echo "==> validate imagens produção (loopback + Reverb)"
bash "$VALIDATE" "$PHP_TAG" "$WEB_TAG"
echo "OK: test-staging-homolog-validate-production-integration"