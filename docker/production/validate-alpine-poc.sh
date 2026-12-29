#!/usr/bin/env bash
# Validação da POC Alpine na VPS (não altera Compose de produção).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TAG="${NEXSHAPE_ALPINE_TAG:-alpine-poc}"
PHP_IMAGE="${NEXSHAPE_PHP_ALPINE_IMAGE:-nexshape-production-php:${TAG}}"
DEBIAN_REF_TAG="${NEXSHAPE_DEBIAN_COMPARE_TAG:-112eb82}"
DEBIAN_IMAGE="${NEXSHAPE_PHP_DEBIAN_IMAGE:-nexshape-production-php:${DEBIAN_REF_TAG}}"
REPORT_ROOT="${NEXSHAPE_ALPINE_REPORT_DIR:-/root/nexshape-security/alpine-poc-${TAG}}"

FAILURES=0
record_failure() {
    log "FALHA: $*"
    FAILURES=$((FAILURES + 1))
}

log() { printf '%s\n' "$*"; }

run_step() {
    local label="$1"
    shift
    log "== ${label} =="
    if "$@"; then
        return 0
    fi
    record_failure "${label}"
    return 0
}

log "== Build POC (linux/amd64) =="
cd "$ROOT"
if ! docker build \
    --platform linux/amd64 \
    -f docker/production/Dockerfile.php-alpine \
    --target php-runtime \
    --build-arg NEXSHAPE_BUILD_VERSION="${TAG}" \
    -t "$PHP_IMAGE" \
    .; then
    record_failure "docker build php-runtime"
fi

run_step "Architectura e PHP-FPM" \
    docker run --rm --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$PHP_IMAGE"

if docker image inspect "$DEBIAN_IMAGE" >/dev/null 2>&1; then
    run_step "Comparar extensões Debian vs Alpine" \
        bash docker/production/compare-php-extensions.sh "$DEBIAN_IMAGE" "$PHP_IMAGE"
else
    log "== Comparar extensões Debian vs Alpine =="
    log "AVISO: imagem Debian ${DEBIAN_IMAGE} ausente — comparação ignorada (não conta como falha)."
fi

log "== Composer audit (vendor na imagem) =="
audit_cid="$(docker create "$PHP_IMAGE")"
audit_workdir="$(mktemp -d "${TMPDIR:-/tmp}/nexshape-alpine-audit.XXXXXX")"
cleanup_audit() {
    docker rm -f "$audit_cid" >/dev/null 2>&1 || true
    rm -rf "$audit_workdir"
}
trap cleanup_audit EXIT
audit_rc=0
if ! docker cp "${audit_cid}:/var/www/html/." "${audit_workdir}/"; then
    record_failure "composer audit (docker cp vendor tree)"
else
    if ! docker run --rm \
        -v "${audit_workdir}:/app" \
        -w /app \
        composer:2 \
        audit --no-ansi; then
        audit_rc=$?
    fi
    if [ "$audit_rc" -ne 0 ]; then
        record_failure "composer audit (exit ${audit_rc})"
    fi
fi
trap - EXIT
cleanup_audit

mkdir -p "$REPORT_ROOT"

SYFT_REF="${NEXSHAPE_SYFT_IMAGE:-anchore/syft@sha256:4cc92b64ca74ffca4c94d4c8fcc01f217731375300be14d0b6eeb2e82eaa110a}"
GRYPE_REF="${NEXSHAPE_GRYPE_IMAGE:-anchore/grype@sha256:621d56d1d68106b787022c81546f7e0a36202a25d1239f0c20195fab8c16f7ea}"
TRIVY_REF="${NEXSHAPE_TRIVY_IMAGE:-aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36}"

log "== Syft SBOM =="
if ! docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$SYFT_REF" \
    "$PHP_IMAGE" -o json >"${REPORT_ROOT}/syft-php-alpine.json"; then
    record_failure "Syft SBOM"
fi

log "== Grype =="
grype_rc=0
if ! docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$GRYPE_REF" \
    "$PHP_IMAGE" -o table >"${REPORT_ROOT}/grype-php-alpine.txt"; then
    grype_rc=$?
fi
case "$grype_rc" in
    0) ;;
    1) log "Grype: achados acima do limiar padrão (exit 1) — ver ${REPORT_ROOT}/grype-php-alpine.txt" ;;
    *)
        record_failure "Grype scan (exit ${grype_rc}, erro de execução)"
        ;;
esac

log "== Trivy =="
trivy_rc=0
if ! docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$TRIVY_REF" \
    image --severity HIGH,CRITICAL "$PHP_IMAGE" >"${REPORT_ROOT}/trivy-php-alpine.txt"; then
    trivy_rc=$?
fi
case "$trivy_rc" in
    0) ;;
    1) log "Trivy: achados HIGH/CRITICAL (exit 1) — ver ${REPORT_ROOT}/trivy-php-alpine.txt" ;;
    *)
        record_failure "Trivy scan (exit ${trivy_rc}, erro de execução)"
        ;;
esac

log "== Tamanho da imagem =="
docker image inspect "$PHP_IMAGE" --format 'SizeBytes={{.Size}}' | tee "${REPORT_ROOT}/image-size.txt"
docker images "$PHP_IMAGE" --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}' | tee -a "${REPORT_ROOT}/image-size.txt"

if docker image inspect "$DEBIAN_IMAGE" >/dev/null 2>&1; then
    log "== Comparativo Grype Debian (referência) =="
    deb_grype_rc=0
    if ! docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$GRYPE_REF" \
        "$DEBIAN_IMAGE" -o table >"${REPORT_ROOT}/grype-php-debian-ref.txt"; then
        deb_grype_rc=$?
    fi
    case "$deb_grype_rc" in
        0|1) ;;
        *)
            record_failure "Grype Debian referência (exit ${deb_grype_rc}, erro de execução)"
            ;;
    esac
fi

log "Relatórios em: $REPORT_ROOT"

if [ "$FAILURES" -gt 0 ]; then
    log ""
    log "Validação Alpine POC concluída com ${FAILURES} falha(s)."
    exit 1
fi

log "Validação Alpine POC concluída sem falhas."
log "Próximo passo: matriz funcional em docs/security/PHP_ALPINE_VALIDATION.md (testes E2E pendentes)."