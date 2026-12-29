#!/usr/bin/env bash
# Testes locais dos scripts Fase 3 (sintaxe + mocks leves). Uso:
#   bash docker/production/test-phase3-scripts.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

SCRIPTS=(
    docker/production/install-php-extensions.sh
    docker/production/validate-build-arch.sh
    docker/production/validate-production-php-image.sh
    docker/production/scan-production-images.sh
    docker/production/docker-entrypoint.sh
)

echo "==> bash -n (syntax)"
for s in "${SCRIPTS[@]}"; do
    bash -n "$s"
    echo "OK $s"
done

if command -v shellcheck >/dev/null 2>&1; then
    echo "==> shellcheck (errors only; SC2016/SC2086 em sh/php -r são esperados)"
    shellcheck -x -e SC2016,SC2086,SC2015 \
        docker/production/install-php-extensions.sh \
        docker/production/validate-build-arch.sh \
        docker/production/validate-production-php-image.sh \
        docker/production/scan-production-images.sh \
        docker/production/test-phase3-scripts.sh || {
        echo "shellcheck reported blocking issues (review above)" >&2
        exit 1
    }
    echo "OK shellcheck"
else
    echo "SKIP shellcheck (not installed)"
fi

echo "==> scan script: missing images must fail fast"
TMPDIR_SCAN="$(mktemp -d)"
export NEXSHAPE_SCAN_REPORT_DIR="$TMPDIR_SCAN/fake-reports"
export NEXSHAPE_IMAGE_TAG=nonexistent-tag-phase3-test
export NEXSHAPE_PHP_IMAGE="nexshape-production-php:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_WEB_IMAGE="nexshape-production-web:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_MYSQL_IMAGE="nexshape-production-mysql:${NEXSHAPE_IMAGE_TAG}"
export NEXSHAPE_REDIS_IMAGE="nexshape-production-redis:${NEXSHAPE_IMAGE_TAG}"
set +e
bash docker/production/scan-production-images.sh >/dev/null 2>&1
rc_missing=$?
set -e
if [ "$rc_missing" -eq 0 ]; then
    echo "FATAL: expected non-zero when images missing" >&2
    exit 1
fi
echo "OK missing-image exit=$rc_missing"

echo "==> scan helpers: SBOM validation"
GOOD_SBOM="$TMPDIR_SCAN/good.json"
printf '%s\n' '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[]}' >"$GOOD_SBOM"
BAD_SBOM="$TMPDIR_SCAN/bad.json"
printf '%s\n' 'not-json' >"$BAD_SBOM"

validate_sbom_json() {
    local sbom="$1"
    if [ ! -s "$sbom" ]; then return 1; fi
    if ! grep -q '"bomFormat"' "$sbom"; then return 1; fi
    if command -v python3 >/dev/null 2>&1; then
        python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$sbom"
    elif command -v jq >/dev/null 2>&1; then
        jq -e . "$sbom" >/dev/null
    fi
}

validate_sbom_json "$GOOD_SBOM"
if validate_sbom_json "$BAD_SBOM" 2>/dev/null; then
    echo "FATAL: bad SBOM should not validate" >&2
    exit 1
fi
echo "OK SBOM validation"

echo "==> grype policy rc simulation"
simulate_grype_policy() {
    local json_ok="$1"
    local policy_fail="$2"
    [ "$json_ok" -eq 1 ] || return 1
    [ "$policy_fail" -eq 1 ] && return 2
    return 0
}
set +e
simulate_grype_policy 1 0; rc=$?
set -e
[ "$rc" -eq 0 ] || exit 1
set +e
simulate_grype_policy 1 1; rc=$?
set -e
[ "$rc" -eq 2 ] || exit 1
set +e
simulate_grype_policy 0 0; rc=$?
set -e
[ "$rc" -eq 1 ] || exit 1
echo "OK grype rc model (1=operational, 2=policy)"

echo "All phase3 script tests passed"
rm -rf "$TMPDIR_SCAN"