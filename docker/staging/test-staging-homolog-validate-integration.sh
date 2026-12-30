#!/usr/bin/env bash
# Integração: imagens Docker reais (fixture) + validador completo.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIXTURE="${ROOT}/docker/staging/fixtures/homolog-validate"
VALIDATE="${ROOT}/docker/staging/validate-staging-homolog-build.sh"
PHP_TAG="nexshape-homolog-validate-php:ci"
WEB_TAG="nexshape-homolog-validate-web:ci"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: docker ausente (integração homolog validate)" >&2
    exit 0
fi

if ! docker info >/dev/null 2>&1; then
    echo "SKIP: docker daemon indisponível" >&2
    exit 0
fi

echo "==> build imagens fixture (Alpine)"
docker build -f "${FIXTURE}/Dockerfile.php" -t "${PHP_TAG}" "${FIXTURE}"
docker build -f "${FIXTURE}/Dockerfile.web" -t "${WEB_TAG}" "${FIXTURE}"

export NEXSHAPE_HOMOLOG_HOST="homolog-nexshape.paivatech.com.br"
export VITE_REVERB_HOST="$NEXSHAPE_HOMOLOG_HOST"
export VITE_REVERB_PORT="443"
export VITE_REVERB_SCHEME="https"
export VITE_REVERB_APP_KEY="test_public_reverb_key"

echo "==> validate imagens reais"
bash "$VALIDATE" "$PHP_TAG" "$WEB_TAG"
echo "OK: test-staging-homolog-validate-integration"