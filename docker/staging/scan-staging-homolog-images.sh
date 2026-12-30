#!/usr/bin/env bash
# Reexecuta scanners nas imagens homolog HTTPS (VPS/CI com grype+trivy instalados).
set -euo pipefail

PHP_IMAGE="${1:?uso: scan-staging-homolog-images.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"
EVIDENCE="${NEXSHAPE_STAGING_EVIDENCE:-./staging-scan-evidence}"
mkdir -p "$EVIDENCE"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"

echo "==> Grype"
grype "$PHP_IMAGE" -o json >"${EVIDENCE}/grype-php-staging-https.json"
grype "$WEB_IMAGE" -o json >"${EVIDENCE}/grype-web-staging-https.json"

echo "==> Trivy"
trivy image --severity HIGH,CRITICAL --exit-code 1 --format json -o "${EVIDENCE}/trivy-php-staging-https.json" "$PHP_IMAGE" || true
trivy image --severity HIGH,CRITICAL --exit-code 1 --format json -o "${EVIDENCE}/trivy-web-staging-https.json" "$WEB_IMAGE" || true

echo "==> Runtime PHP-FPM (imagem PHP)"
docker run --rm --entrypoint /usr/local/bin/nexshape-validate-php-fpm-runtime.sh "$PHP_IMAGE"
docker run --rm --entrypoint /usr/local/bin/nexshape-fcgi-ping.sh "$PHP_IMAGE"
bash "${ROOT}/docker/production/test-php-fpm-exit78-regression.sh" "$PHP_IMAGE"
bash "${ROOT}/docker/production/test-php-fpm-log-rotation.sh" "$PHP_IMAGE"

echo "Evidências em ${EVIDENCE}"
echo "Compare com docs/security/PHP_ALPINE_VALIDATION.md — não classificar divergências sem comprovação."