#!/usr/bin/env bash
# Validação da POC Alpine na VPS (não altera Compose de produção).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TAG="${NEXSHAPE_ALPINE_TAG:-alpine-poc}"
PHP_IMAGE="${NEXSHAPE_PHP_ALPINE_IMAGE:-nexshape-production-php:${TAG}}"
DEBIAN_REF_TAG="${NEXSHAPE_DEBIAN_COMPARE_TAG:-112eb82}"
DEBIAN_IMAGE="${NEXSHAPE_PHP_DEBIAN_IMAGE:-nexshape-production-php:${DEBIAN_REF_TAG}}"
REPORT_ROOT="${NEXSHAPE_ALPINE_REPORT_DIR:-/root/nexshape-security/alpine-poc-${TAG}}"

export NEXSHAPE_GRYPE_FAIL_ON="${NEXSHAPE_GRYPE_FAIL_ON:-high}"
export NEXSHAPE_TRIVY_SEVERITY="${NEXSHAPE_TRIVY_SEVERITY:-HIGH,CRITICAL}"

FAILURES=0
POLICY_REPROVALS=0
BUILD_OK=1

record_failure() {
    log "FALHA operacional: $*"
    FAILURES=$((FAILURES + 1))
}

record_policy_reproval() {
    log "REPROVAÇÃO de política (scanner): $*"
    POLICY_REPROVALS=$((POLICY_REPROVALS + 1))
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
set +e
docker build \
    --platform linux/amd64 \
    -f docker/production/Dockerfile.php-alpine \
    --target php-runtime \
    --build-arg NEXSHAPE_BUILD_VERSION="${TAG}" \
    -t "$PHP_IMAGE" \
    .
build_rc=$?
set -e
if [ "$build_rc" -ne 0 ]; then
    BUILD_OK=0
    record_failure "docker build php-runtime (exit ${build_rc})"
    log ""
    log "Build falhou — validações que dependem de ${PHP_IMAGE} foram omitidas (tag antiga não é reutilizada)."
    log "Relatórios parciais em: $REPORT_ROOT"
    exit 1
fi

run_step "Architectura e PHP-FPM" \
    docker run --rm --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$PHP_IMAGE"

run_step "PHP-FPM runtime (exit 78 / gosu / detached)" \
    bash docker/production/validate-production-php-image.sh "$PHP_IMAGE"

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
mkdir -p "$REPORT_ROOT"
audit_log="${REPORT_ROOT}/composer-audit.txt"
set +e
docker cp "${audit_cid}:/var/www/html/." "${audit_workdir}/"
cp_rc=$?
if [ "$cp_rc" -eq 0 ]; then
    docker run --rm \
        -v "${audit_workdir}:/app" \
        -w /app \
        composer:2 \
        audit --no-ansi 2>&1 | tee "$audit_log"
    audit_rc=$?
else
    audit_rc=$cp_rc
    echo "docker cp failed (exit ${cp_rc})" | tee "$audit_log"
fi
set -e
if [ "$audit_rc" -ne 0 ]; then
    record_failure "composer audit (exit ${audit_rc}); ver ${audit_log}"
fi
trap - EXIT
cleanup_audit

log "== Scanner integrado (Syft + Grype + Trivy) =="
log "Política: Grype --fail-on ${NEXSHAPE_GRYPE_FAIL_ON}; Trivy severity ${NEXSHAPE_TRIVY_SEVERITY}"
export NEXSHAPE_SCAN_REPORT_DIR="${REPORT_ROOT}/integrated-scan"
export NEXSHAPE_SCAN_IMAGES="$PHP_IMAGE"
export NEXSHAPE_IMAGE_TAG="${TAG}"
export NEXSHAPE_PHP_IMAGE="$PHP_IMAGE"
set +e
bash docker/production/scan-production-images.sh 2>&1 | tee "${REPORT_ROOT}/integrated-scan-console.log"
scan_rc=$?
set -e
case "$scan_rc" in
    0)
        log "Scanner integrado: sem falhas operacionais nem reprovação de política."
        ;;
    1)
        record_failure "scanner integrado — erro operacional (exit 1); ver ${NEXSHAPE_SCAN_REPORT_DIR}/summary.txt"
        ;;
    2)
        record_policy_reproval "scanner integrado — achados High/Critical (exit 2); evidências em ${NEXSHAPE_SCAN_REPORT_DIR}"
        ;;
    *)
        record_failure "scanner integrado — exit inesperado ${scan_rc}"
        ;;
esac

log "== Tamanho da imagem =="
docker image inspect "$PHP_IMAGE" --format 'SizeBytes={{.Size}}' | tee "${REPORT_ROOT}/image-size.txt"
docker images "$PHP_IMAGE" --format 'table {{.Repository}}\t{{.Tag}}\t{{.Size}}' | tee -a "${REPORT_ROOT}/image-size.txt"

if docker image inspect "$DEBIAN_IMAGE" >/dev/null 2>&1; then
    log "== Comparativo Grype Debian (referência, scanner legado) =="
    GRYPE_REF="${NEXSHAPE_GRYPE_IMAGE:-anchore/grype@sha256:621d56d1d68106b787022c81546f7e0a36202a25d1239f0c20195fab8c16f7ea}"
    set +e
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock "$GRYPE_REF" \
        "$DEBIAN_IMAGE" -o table >"${REPORT_ROOT}/grype-php-debian-ref.txt"
    deb_grype_rc=$?
    set -e
    case "$deb_grype_rc" in
        0|1) ;;
        *)
            record_failure "Grype Debian referência (exit ${deb_grype_rc}, erro de execução)"
            ;;
    esac
fi

{
    echo "alpine_poc_validation"
    echo "php_image=$PHP_IMAGE"
    echo "build_ok=$BUILD_OK"
    echo "operational_failures=$FAILURES"
    echo "policy_reprovals=$POLICY_REPROVALS"
    echo "integrated_scan_exit=$scan_rc"
    echo "report_root=$REPORT_ROOT"
} >"${REPORT_ROOT}/validation-summary.txt"

log "Relatórios em: $REPORT_ROOT"

if [ "$FAILURES" -gt 0 ]; then
    log ""
    log "Validação Alpine POC concluída com ${FAILURES} falha(s) operacional(is)."
    exit 1
fi

if [ "$POLICY_REPROVALS" -gt 0 ]; then
    log ""
    log "Validação concluída sem falhas operacionais; ${POLICY_REPROVALS} reprovação(ões) de política registrada(s) (não contam como erro de script)."
fi

log "Validação Alpine POC concluída sem falhas operacionais."
log "Próximo passo: homologação funcional — docs/security/STAGING_HOMOLOGATION_PLAN.md"