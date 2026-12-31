#!/usr/bin/env bash
# Valida merge Compose staging: base + internal + resource-limits [+ ingress opcional].
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"
# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"
# shellcheck source=docker/staging/staging-compose-diagnose.sh
. "${ROOT}/docker/staging/staging-compose-diagnose.sh"

run_python3() {
    command -v python3 >/dev/null 2>&1 && python3 "$@" && return
    py -3 "$@"
}

TMP="$(mktemp -d)"
_MERGE_ENV_CREATED=0
_cleanup() {
    if [ "$_MERGE_ENV_CREATED" = "1" ]; then
        rm -f "${ROOT}/docker/.env.staging"
    fi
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
unset NEXSHAPE_STAGING_PROJECT
unset COMPOSE_PROFILES

# Serviços PHP referenciam env_file: .env.staging (relativo a docker/) — obrigatório para config.
CANONICAL_ENV="${ROOT}/docker/.env.staging"
if [ ! -f "$CANONICAL_ENV" ]; then
    staging_ci_write_synthetic_env_to "$CANONICAL_ENV"
    _MERGE_ENV_CREATED=1
fi
chmod 600 "$CANONICAL_ENV" 2>/dev/null || true
export ENV_FILE="$CANONICAL_ENV"
export STAGING_COMPOSE_PROJECT_NAME=nexshape-staging-1
export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1

staging_compose_run_config() {
    local out_json="$1"
    local log_file="$2"
    staging_compose_build_cmd || return 1
    (
        cd "$ROOT"
        set +e
        "${STAGING_COMPOSE_CMD[@]}" config --format json >"$out_json" 2>"$log_file"
        echo $? >"${log_file}.rc"
    )
    local rc
    rc="$(cat "${log_file}.rc")"
    if [ "$rc" -ne 0 ]; then
        staging_compose_print_diagnosis "$rc" "$log_file" >&2
        return "$rc"
    fi
    return 0
}

merge_and_validate() {
    local mode="$1"
    export NEXSHAPE_STAGING_INGRESS="${2:-0}"
    local json="${TMP}/compose-${mode}.json"
    local log="${TMP}/compose-${mode}.log"
    if ! staging_compose_run_config "$json" "$log"; then
        if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
            echo "FATAL: docker compose config falhou (modo ${mode})" >&2
            exit 1
        fi
        echo "SKIP: docker compose config falhou (modo ${mode}) — ver diagnose acima"
        exit 0
    fi
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$json"
    NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1 run_python3 \
        "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$json"
    echo "OK merge ${mode}"
}

merge_and_validate "ssh-tunnel" 0
merge_and_validate "ingress-https" 1

echo "OK: test-staging-compose-merge.sh"