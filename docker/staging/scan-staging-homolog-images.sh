#!/usr/bin/env bash
# Scan homolog HTTPS — PHP + Web (Grype/Trivy via Docker ou host, sem mascarar falhas operacionais).
# Uso: scan-staging-homolog-images.sh <php-image> <web-image>
# Exit: 0 OK | 1 falha operacional (runtime ou scanner) | 2 reprovação por vulnerabilidades (policy Strict)
set -euo pipefail

PHP_IMAGE="${1:?uso: scan-staging-homolog-images.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TAG="${NEXSHAPE_IMAGE_TAG:-staging-https}"
EVIDENCE="${NEXSHAPE_STAGING_EVIDENCE:-${NEXSHAPE_SCAN_REPORT_DIR:-./staging-scan-evidence/${TAG}}}"
TEST_APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:2fl+KtvkdphvQyEfm3rpsGEHFVlY2oWdt0X45N5AaxE=}"

export NEXSHAPE_SCAN_REPORT_DIR="$EVIDENCE"
export NEXSHAPE_SCAN_IMAGES="${PHP_IMAGE},${WEB_IMAGE}"
export NEXSHAPE_PHP_IMAGE="$PHP_IMAGE"
export NEXSHAPE_WEB_IMAGE="$WEB_IMAGE"
export NEXSHAPE_IMAGE_TAG="$TAG"

mkdir -p "$EVIDENCE"

# VPS homolog: 2 vCPU / ~8 GiB — limites opcionais para containers temporários de runtime.
RUNTIME_MEM="${NEXSHAPE_STAGING_RUNTIME_MEM:-1536m}"
RUNTIME_CPUS="${NEXSHAPE_STAGING_RUNTIME_CPUS:-1.5}"
RUNTIME_PIDS="${NEXSHAPE_STAGING_RUNTIME_PIDS:-256}"

runtime_docker_run() {
    docker run --rm \
        --platform linux/amd64 \
        --network none \
        --memory="$RUNTIME_MEM" \
        --cpus="$RUNTIME_CPUS" \
        --pids-limit="$RUNTIME_PIDS" \
        "$@"
}

run_step() {
    local label="$1"
    shift
    echo "==> [INÍCIO] ${label}"
    set +e
    "$@"
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "==> [OK] ${label} (exit=0)"
        return 0
    fi
    echo "==> [FALHA RUNTIME] ${label} (exit=${rc})" >&2
    exit "$rc"
}

run_scan_step() {
    echo "==> [INÍCIO] Grype/Trivy/SBOM — PHP+Web, policy Strict (falha operacional ≠ reprovação CVE)"
    set +e
    # scan_main termina com exit (não return) — subshell preserva logs e código abaixo.
    ( scan_main )
    local rc=$?
    set -e
    case "$rc" in
        0)
            echo "==> [OK] scan vulnerabilidades (exit=0)"
            ;;
        1)
            echo "==> [FALHA OPERACIONAL] scanner/SBOM (exit=1) — evidências: ${EVIDENCE}" >&2
            ;;
        2)
            echo "==> [REPROVAÇÃO CVE] policy Strict (exit=2) — evidências: ${EVIDENCE}" >&2
            ;;
        *)
            echo "==> [FALHA] scan (exit=${rc})" >&2
            ;;
    esac
    return "$rc"
}

# FastCGI ping real está dentro de nexshape-validate-php-fpm-runtime.sh (FPM iniciado).
run_step "nexshape-validate-php-fpm-runtime.sh (arranque FPM + FastCGI integrado)" \
    runtime_docker_run \
    -e NEXSHAPE_TEST_APP_KEY="$TEST_APP_KEY" \
    -e APP_KEY="$TEST_APP_KEY" \
    --entrypoint /usr/local/bin/nexshape-validate-php-fpm-runtime.sh \
    "$PHP_IMAGE"

run_step "test-php-fpm-exit78-regression.sh" \
    bash "${ROOT}/docker/production/test-php-fpm-exit78-regression.sh" "$PHP_IMAGE"

run_step "test-php-fpm-log-rotation.sh" \
    bash "${ROOT}/docker/production/test-php-fpm-log-rotation.sh" "$PHP_IMAGE"

# shellcheck source=docker/production/scan-production-images.sh
. "${ROOT}/docker/production/scan-production-images.sh"

set +e
run_scan_step
scan_rc=$?
set -e

echo "Evidências em ${EVIDENCE}"
echo "Compare com docs/security/PHP_ALPINE_VALIDATION.md — divergências exigem comprovação."
exit "$scan_rc"