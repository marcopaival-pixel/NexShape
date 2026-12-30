#!/usr/bin/env bash
# Build PHP Alpine + Nginx/web com VITE_REVERB_* para homolog HTTPS (executar na VPS após merge).
# NÃO rebuild MySQL/Redis. Preserva tags anteriores na máquina para rollback.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

# Tag imutável = SHA do commit corrigido (ex. 0bfc4c0). Não reutilizar tags antigas.
BUILD_VERSION="${NEXSHAPE_BUILD_VERSION:?Defina NEXSHAPE_BUILD_VERSION (git rev-parse --short HEAD)}"
PHP_TAG="nexshape-production-php:alpine-${BUILD_VERSION}"
WEB_TAG="nexshape-production-web:${BUILD_VERSION}"

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:?Defina VITE_REVERB_APP_KEY (igual REVERB_APP_KEY no .env.staging)}"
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

echo "==> Build PHP (Alpine) ${PHP_TAG}"
docker build -f docker/production/Dockerfile.php-alpine \
    --target php-runtime \
    --build-arg "NEXSHAPE_BUILD_VERSION=alpine-${BUILD_VERSION}" \
    "${COMMON_VITE[@]}" \
    -t "${PHP_TAG}" \
    .

echo "==> Build Web (Nginx) ${WEB_TAG}"
docker build -f docker/production/Dockerfile \
    --target nginx-runtime \
    --build-arg "NEXSHAPE_BUILD_VERSION=${BUILD_VERSION}" \
    "${COMMON_VITE[@]}" \
    -t "${WEB_TAG}" \
    .

echo "OK: imagens locais"
echo "  NEXSHAPE_PHP_IMAGE=${PHP_TAG}"
echo "  NEXSHAPE_WEB_IMAGE=${WEB_TAG}"
echo "Validar: bash docker/staging/validate-staging-homolog-build.sh ${PHP_TAG} ${WEB_TAG}"