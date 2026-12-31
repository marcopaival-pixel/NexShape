#!/usr/bin/env bash
# Ficheiros Compose staging 1 — ordem obrigatória (isolamento + limites; ingress opcional).
# shellcheck disable=SC2034
set -euo pipefail

_staging_compose_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGING_REPO_ROOT="${STAGING_REPO_ROOT:-$(cd "${_staging_compose_lib_dir}/../.." && pwd)}"

STAGING_COMPOSE_FILE="${STAGING_COMPOSE_FILE:-${STAGING_REPO_ROOT}/docker/compose.staging.yaml}"
STAGING_COMPOSE_NETWORK_INTERNAL="${STAGING_COMPOSE_NETWORK_INTERNAL:-${STAGING_REPO_ROOT}/docker/compose.staging.network-internal.yaml}"
STAGING_COMPOSE_RESOURCE_LIMITS="${STAGING_COMPOSE_RESOURCE_LIMITS:-${STAGING_REPO_ROOT}/docker/compose.staging.resource-limits.yaml}"
STAGING_COMPOSE_INGRESS="${STAGING_COMPOSE_INGRESS:-${STAGING_REPO_ROOT}/docker/compose.staging.ingress.yaml}"
STAGING_BACKEND_NETWORK_NAME="${STAGING_BACKEND_NETWORK_NAME:-nexshape-staging-1-net}"

# Homologação privada (túnel SSH): compose.staging.yaml + network-internal + resource-limits
# Homologação HTTPS: os três anteriores + compose.staging.ingress.yaml (NEXSHAPE_STAGING_INGRESS=1 — só manual)

staging_compose_required_files_exist() {
    local f
    for f in "$STAGING_COMPOSE_FILE" "$STAGING_COMPOSE_NETWORK_INTERNAL" "$STAGING_COMPOSE_RESOURCE_LIMITS"; do
        if [ ! -f "$f" ]; then
            echo "FATAL: ficheiro Compose ausente: $f" >&2
            return 1
        fi
    done
    if [ "${NEXSHAPE_STAGING_INGRESS:-}" = "1" ] && [ ! -f "$STAGING_COMPOSE_INGRESS" ]; then
        echo "FATAL: ingress activo mas ausente: $STAGING_COMPOSE_INGRESS" >&2
        return 1
    fi
    return 0
}

# Projeto efetivo do CLI Compose (após STAGING_COMPOSE_PROJECT_NAME / PROJECT_NAME).
staging_compose_resolve_project_name() {
    printf '%s' "${STAGING_COMPOSE_PROJECT_NAME:-${PROJECT_NAME:-${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}}}"
}

_staging_compose_project_name() {
    staging_compose_resolve_project_name
}

# staging_admin_entry_init zera STAGING_COMPOSE_PROJECT_NAME se PROJECT_NAME ainda não estiver definido —
# obrigatório para stacks descartáveis no CI.
staging_compose_bind_ephemeral_project() {
    local project="${1:?project}"
    STAGING_COMPOSE_PROJECT_NAME="$project"
    PROJECT_NAME="$project"
    export COMPOSE_PROJECT_NAME="$project"
}

# docker compose -f docker/... exige cwd = raiz do monorepo.
staging_compose_exec() {
    local repo="${STAGING_REPO_ROOT:?STAGING_REPO_ROOT obrigatório}"
    staging_compose_build_cmd || return 1
    ( cd "$repo" && "${STAGING_COMPOSE_CMD[@]}" "$@" )
}

# Preenche STAGING_COMPOSE_CMD (array) — project, ficheiros, --env-file.
# Variáveis: ENV_FILE; projeto via STAGING_COMPOSE_PROJECT_NAME (preferido) ou NEXSHAPE_STAGING_PROJECT.
staging_compose_build_cmd() {
    staging_compose_required_files_exist || return 1
    local env_file_arg="${ENV_FILE:?ENV_FILE obrigatório}"
    local compose_file="$STAGING_COMPOSE_FILE"
    local net_file="$STAGING_COMPOSE_NETWORK_INTERNAL"
    local limits_file="$STAGING_COMPOSE_RESOURCE_LIMITS"
    local repo="${STAGING_REPO_ROOT:-}"
    if [ -n "$repo" ]; then
        case "$env_file_arg" in
            "$repo"/*) env_file_arg="${env_file_arg#"$repo"/}" ;;
        esac
        case "$compose_file" in
            "$repo"/*) compose_file="${compose_file#"$repo"/}" ;;
        esac
        case "$net_file" in
            "$repo"/*) net_file="${net_file#"$repo"/}" ;;
        esac
        case "$limits_file" in
            "$repo"/*) limits_file="${limits_file#"$repo"/}" ;;
        esac
    fi
    STAGING_COMPOSE_CMD=(
        docker compose -p "$(_staging_compose_project_name)"
        -f "$compose_file"
        -f "$net_file"
        -f "$limits_file"
        --env-file "$env_file_arg"
    )
    if [ "${NEXSHAPE_STAGING_INGRESS:-}" = "1" ]; then
        local ingress_file="$STAGING_COMPOSE_INGRESS"
        if [ -n "$repo" ]; then
            case "$ingress_file" in
                "$repo"/*) ingress_file="${ingress_file#"$repo"/}" ;;
            esac
        fi
        STAGING_COMPOSE_CMD+=(-f "$ingress_file")
    fi
    return 0
}

# Montagem centralizada do array Compose após staging_admin_entry_init (staging-guards.sh).
staging_admin_build_compose_cmd() {
    staging_compose_build_cmd
}