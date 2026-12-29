#!/usr/bin/env bash
# Validação da POC Alpine na VPS (não altera Compose de produção).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TAG="${NEXSHAPE_ALPINE_TAG:-alpine-poc}"
PHP_IMAGE="${NEXSHAPE_PHP_ALPINE_IMAGE:-nexshape-production-php:${TAG}}"
DEBIAN_REF_TAG="${NEXSHAPE_DEBIAN_COMPARE_TAG:-112eb82}"
DEBIAN_IMAGE="${NEXSHAPE_PHP_DEBIAN_IMAGE:-nexshape-production-php:${DEBIAN_REF_TAG}}"
REPORT_ROOT="${NEXSHAPE_ALPINE_REPORT_DIR:-/root/nexshape-security/alpine-poc-${TAG}}"

log() { printf '%s\n' "$*"; }

log "== Build POC (linux/amd64) =="
cd "$ROOT"
docker build \
    --platform linux/amd64 \
    -f docker/production/Dockerfile.php-alpine \
    --target php-runtime \
    --build-arg NEXSHAPE_BUILD_VERSION="${TAG}" \
    -t "$PHP_IMAGE" \
    .

log "== Architectura e PHP-FPM =="
docker run --rm --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$PHP_IMAGE"

log "== Comparar extensões Debian vs Alpine =="
bash docker/production/compare-php-extensions.sh "$DEBIAN_IMAGE" "$PHP_IMAGE"

log "== Composer audit (vendor na imagem) =="
audit_cid="$(docker create "$PHP_IMAGE")"
docker run --rm \
    --volumes-from "$audit_cid" \
    -w /var/www/html \
    composer:2 \
    audit --no-ansi || true
docker rm -f "$audit_cid" >/dev/null

mkdir -p "$REPORT_ROOT"

SYFT_REF="${NEXSHAPE_SYFT_IMAGE:-anchore/syft@sha256:4cc92b64ca74ffca4c94d4c8fcc01f217731375300be14d0b6eeb2e82eaa110a}"
GRYPE_REF="${NEXSHAPE_GRYPE_IMAGE:-anchore/grype@sha256:621d56d1d68106b787022c81546f7e0a36202a25d1239f0c20195fab8c16f7ea}"
TRIVY_REF="${NEXSHAPE_TRIVY_IMAGE:-aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36}"

log "== Syft SBOM =="
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$SYFT_REF" \
    "$PHP_IMAGE" -o json >"${REPORT_ROOT}/syft-php-alpine.json"

log "== Grype =="
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$GRYPE_REF" \
    "$PHP_IMAGE" -o table >"${REPORT_ROOT}/grype-php-alpine.txt" || true

log "== Trivy =="
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$TRIVY_REF" \
    image --severity HIGH,CRITICAL "$PHP_IMAGE" >"${REPORT_ROOT}/trivy-php-alpine.txt" || true

log "== Tamanho da imagem =="
docker image inspect "$PHP_IMAGE" --format 'SizeBytes={{.Size}}' | tee "${REPORT_ROOT}/image-size.txt"
docker images "$PHP_IMAGE" --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}' | tee -a "${REPORT_ROOT}/image-size.txt"

if docker image inspect "$DEBIAN_IMAGE" >/dev/null 2>&1; then
    log "== Comparativo Grype Debian (referência) =="
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$GRYPE_REF" \
        "$DEBIAN_IMAGE" -o table >"${REPORT_ROOT}/grype-php-debian-ref.txt" || true
fi

log "Relatórios em: $REPORT_ROOT"
log "Próximo passo: matriz funcional em docs/security/PHP_ALPINE_VALIDATION.md (testes E2E pendentes)."