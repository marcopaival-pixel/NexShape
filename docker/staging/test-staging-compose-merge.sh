#!/usr/bin/env bash
# Valida merge Compose staging: base + internal + resource-limits [+ ingress opcional].
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"
# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

run_python3() {
    command -v python3 >/dev/null 2>&1 && python3 "$@" && return
    py -3 "$@"
}

TMP="$(mktemp -d)"
_cleanup() {
    staging_ci_cleanup_provisioned_canonical_env
    rm -rf "$TMP"
}
trap '_cleanup' EXIT

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: docker não disponível"
    exit 0
fi

export STAGING_REPO_ROOT="$ROOT"
staging_ci_provision_canonical_env_if_missing
export ENV_FILE="$(staging_ci_canonical_env_path)"
export STAGING_COMPOSE_PROJECT_NAME=nexshape-staging-1
export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1

merge_and_validate() {
    local mode="$1"
    export NEXSHAPE_STAGING_INGRESS="${2:-0}"
    staging_compose_build_cmd
    local json="${TMP}/compose-${mode}.json"
    "${STAGING_COMPOSE_CMD[@]}" config --format json >"$json"
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$json"
    NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1 run_python3 \
        "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$json"
    echo "OK merge ${mode}"
}

merge_and_validate "ssh-tunnel" 0
merge_and_validate "ingress-https" 1

echo "OK: test-staging-compose-merge.sh"