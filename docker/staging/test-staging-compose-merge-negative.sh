#!/usr/bin/env bash
# Regressão negativa — merge Compose e diagnóstico (sem Docker real obrigatório).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/staging-compose-diagnose.sh
. "${ROOT}/docker/staging/staging-compose-diagnose.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

expect_fail() {
    local label="$1"
    shift
    set +e
    "$@" >/dev/null 2>&1
    local rc=$?
    set -e
    [ "$rc" -ne 0 ] || { echo "FATAL: esperava falha: $label" >&2; exit 1; }
    echo "OK fail-fast: $label"
}

echo "==> diagnóstico sanitiza segredos"
LOG="${TMP}/fake.log"
printf '%s\n' 'error: DB_PASSWORD=super_secret_value' 'APP_KEY=base64:abcd' >"$LOG"
OUT="$(staging_compose_sanitize_log <"$LOG")"
echo "$OUT" | grep -q '<redacted>' || { echo "FATAL: sanitize" >&2; exit 1; }
echo "$OUT" | grep -q 'super_secret_value' && { echo "FATAL: vazou password" >&2; exit 1; }
echo OK sanitize

echo "==> validate-compose-resource-limits (fixture sem deploy)"
expect_fail "missing overlay" python3 "${ROOT}/docker/staging/validate-compose-resource-limits.py" \
    "${ROOT}/docker/staging/fixtures/compose-effective-missing-resource-limits.json"

echo "==> staging_compose_required_files_exist (overlay ausente simulado)"
MISSING_DIR="${TMP}/missing"
mkdir -p "$MISSING_DIR/docker"
cp "${ROOT}/docker/compose.staging.yaml" "$MISSING_DIR/docker/"
export STAGING_REPO_ROOT="$MISSING_DIR"
export STAGING_COMPOSE_FILE="${MISSING_DIR}/docker/compose.staging.yaml"
export STAGING_COMPOSE_NETWORK_INTERNAL="${MISSING_DIR}/docker/compose.staging.network-internal.yaml"
export STAGING_COMPOSE_RESOURCE_LIMITS="${MISSING_DIR}/docker/compose.staging.resource-limits.yaml"
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"
expect_fail "network-internal ausente" staging_compose_required_files_exist

echo "OK: test-staging-compose-merge-negative.sh"