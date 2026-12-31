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
    rm -f "${ROOT}/docker/.env.staging.ci-merge-tmp" "${ROOT}/docker/.env.staging.ci-merge-tmp.bak"
    rm -rf "$TMP"
}
trap '_cleanup' EXIT

if ! command -v docker >/dev/null 2>&1; then
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
        echo "FATAL: docker obrigatório no CI" >&2
        exit 1
    fi
    echo "SKIP: docker não disponível"
    exit 0
fi

export STAGING_REPO_ROOT="$ROOT"

# Probe rápido — Docker Desktop + checkout /mnt/c pode falhar fora do runner Linux.
if ! (cd "$ROOT" && docker compose -f docker/compose.staging.yaml config >/dev/null 2>&1); then
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
        echo "FATAL: docker compose config falhou no runner CI" >&2
        exit 1
    fi
    echo "SKIP: docker compose merge (host Docker não resolve paths do checkout)"
    exit 0
fi
# Env sintético em path relativo ao repo (docker/…).
CI_ENV_REL="docker/.env.staging.ci-merge-tmp"
CI_ENV_ABS="${ROOT}/${CI_ENV_REL}"
staging_ci_write_synthetic_env_to "$CI_ENV_ABS"
chmod 600 "$CI_ENV_ABS" 2>/dev/null || true
export ENV_FILE="$CI_ENV_ABS"
export STAGING_COMPOSE_PROJECT_NAME=nexshape-staging-1
export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1

merge_and_validate() {
    local mode="$1"
    export NEXSHAPE_STAGING_INGRESS="${2:-0}"
    staging_compose_build_cmd
    local json="${TMP}/compose-${mode}.json"
    (cd "$ROOT" && "${STAGING_COMPOSE_CMD[@]}" config --format json >"$json")
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$json"
    NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1 run_python3 \
        "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$json"
    echo "OK merge ${mode}"
}

merge_and_validate "ssh-tunnel" 0
merge_and_validate "ingress-https" 1

echo "OK: test-staging-compose-merge.sh"