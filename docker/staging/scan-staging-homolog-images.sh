#!/usr/bin/env bash
# Scan homolog HTTPS — PHP + Web (Grype/Trivy via Docker ou host, sem mascarar falhas operacionais).
# Uso: scan-staging-homolog-images.sh <php-image> <web-image>
# Exit: 0 OK | 1 falha operacional | 2 reprovação por vulnerabilidades (policy Strict)
set -euo pipefail

PHP_IMAGE="${1:?uso: scan-staging-homolog-images.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TAG="${NEXSHAPE_IMAGE_TAG:-staging-https}"
EVIDENCE="${NEXSHAPE_STAGING_EVIDENCE:-${NEXSHAPE_SCAN_REPORT_DIR:-./staging-scan-evidence/${TAG}}}"

export NEXSHAPE_SCAN_REPORT_DIR="$EVIDENCE"
export NEXSHAPE_SCAN_IMAGES="${PHP_IMAGE},${WEB_IMAGE}"
export NEXSHAPE_PHP_IMAGE="$PHP_IMAGE"
export NEXSHAPE_WEB_IMAGE="$WEB_IMAGE"
export NEXSHAPE_IMAGE_TAG="$TAG"

mkdir -p "$EVIDENCE"

echo "==> Runtime PHP-FPM (imagem PHP)"
docker run --rm --entrypoint /usr/local/bin/nexshape-validate-php-fpm-runtime.sh "$PHP_IMAGE"
docker run --rm --entrypoint /usr/local/bin/nexshape-fcgi-ping.sh "$PHP_IMAGE"
bash "${ROOT}/docker/production/test-php-fpm-exit78-regression.sh" "$PHP_IMAGE"
bash "${ROOT}/docker/production/test-php-fpm-log-rotation.sh" "$PHP_IMAGE"

# shellcheck source=docker/production/scan-production-images.sh
. "${ROOT}/docker/production/scan-production-images.sh"
scan_main

echo "Evidências em ${EVIDENCE}"
echo "Compare com docs/security/PHP_ALPINE_VALIDATION.md — divergências exigem comprovação."