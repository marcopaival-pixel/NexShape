#!/usr/bin/env bash
# Reproduz scan local alinhado ao Coolify (Syft + Grype). Uso na VPS:
#   NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
set -euo pipefail

TAG="${NEXSHAPE_IMAGE_TAG:-local}"
PHP_IMAGE="${NEXSHAPE_PHP_IMAGE:-nexshape-production-php:${TAG}}"
WEB_IMAGE="${NEXSHAPE_WEB_IMAGE:-nexshape-production-web:${TAG}}"
MYSQL_IMAGE="${NEXSHAPE_MYSQL_IMAGE:-nexshape-production-mysql:${TAG}}"
REDIS_IMAGE="${NEXSHAPE_REDIS_IMAGE:-nexshape-production-redis:${TAG}}"

for img in "$PHP_IMAGE" "$WEB_IMAGE" "$MYSQL_IMAGE" "$REDIS_IMAGE"; do
  if ! docker image inspect "$img" >/dev/null 2>&1; then
    echo "FATAL: missing image $img (build/pull before scan)" >&2
    exit 1
  fi
done

scan_one() {
  local img="$1"
  echo "==> SBOM (Syft) $img"
  syft "$img" -o cyclonedx-json | head -c 4096 >/dev/null || true
  echo "==> Grype $img"
  grype "$img" --fail-on high -o table | tail -n 40
}

for img in "$PHP_IMAGE" "$WEB_IMAGE" "$MYSQL_IMAGE" "$REDIS_IMAGE"; do
  scan_one "$img"
done

echo "OK: four images scanned (Strict policy: investigate any High/Critical above)"