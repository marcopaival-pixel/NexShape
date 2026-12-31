#!/usr/bin/env bash
# Diagnóstico sanitizado para falhas docker compose config (sem secrets).
set -euo pipefail

# Redige valores sensíveis em linhas de log.
staging_compose_sanitize_log() {
    sed -E \
        -e 's/(APP_KEY|PASSWORD|SECRET|TOKEN|REVERB_APP_SECRET)=[^[:space:]"'\'']+/\1=<redacted>/gi' \
        -e 's/(-p)([^[:space:]]+)/\1<redacted>/g' \
        -e 's/(mysqladmin[^]]*-p)[^]]*/\1<redacted>/gi'
}

# Imprime contexto para falhas de merge/config (stdout).
staging_compose_print_diagnosis() {
    local exit_code="${1:-1}"
    local compose_log="${2:-}"
    local root="${STAGING_REPO_ROOT:-$(pwd)}"

    echo "=== compose merge diagnose (sanitized) ==="
    echo "exit_code=${exit_code}"
    echo "cwd_expected=${root}"
    echo "pwd_actual=$(pwd)"
    echo "github_actions=${GITHUB_ACTIONS:-}"
    echo "compose_project=${STAGING_COMPOSE_PROJECT_NAME:-${COMPOSE_PROJECT_NAME:-}}"
    echo "nexshape_staging_ingress=${NEXSHAPE_STAGING_INGRESS:-0}"
    echo "nexshape_staging_project_shell=${NEXSHAPE_STAGING_PROJECT:-<unset>}"
    echo "compose_profiles=${COMPOSE_PROFILES:-<unset>}"

    if command -v docker >/dev/null 2>&1; then
        echo "docker_client=$(docker version --format 'client={{.Client.Version}}' 2>/dev/null || echo unknown)"
        echo "docker_server=$(docker version --format 'server={{.Server.Version}}' 2>/dev/null || echo unknown)"
        echo "docker_compose=$(docker compose version 2>/dev/null || echo unknown)"
    else
        echo "docker_client=missing"
    fi

    local files=(
        "docker/compose.staging.yaml"
        "docker/compose.staging.network-internal.yaml"
        "docker/compose.staging.resource-limits.yaml"
        "docker/compose.staging.ingress.yaml"
    )
    local rel env_rel
    env_rel="${ENV_FILE:-}"
    case "$env_rel" in
        "$root"/*) env_rel="${env_rel#"$root"/}" ;;
    esac
    echo "env_file=${env_rel:-<unset>}"
    if [ -n "${ENV_FILE:-}" ] && [ -f "${ENV_FILE}" ]; then
        echo "env_file_exists=yes"
    else
        echo "env_file_exists=no"
    fi
  if [ -f "${root}/docker/.env.staging" ]; then
        echo "docker/.env.staging_exists=yes (required by service env_file in compose)"
    else
        echo "docker/.env.staging_exists=no"
    fi

    echo "overlay_order_base=compose.staging.yaml -> network-internal.yaml -> resource-limits.yaml"
    if [ "${NEXSHAPE_STAGING_INGRESS:-}" = "1" ]; then
        echo "overlay_order_ingress=+ compose.staging.ingress.yaml"
    fi

    for rel in "${files[@]}"; do
        if [ -f "${root}/${rel}" ]; then
            echo "file_ok ${rel}"
        else
            echo "file_missing ${rel}"
        fi
    done

    if [ -n "${STAGING_COMPOSE_CMD[*]:-}" ]; then
        echo -n "compose_cmd="
        printf '%q ' "${STAGING_COMPOSE_CMD[@]}"
        echo ""
    fi

    if [ -n "$compose_log" ] && [ -f "$compose_log" ]; then
        echo "--- docker compose stderr/stdout (sanitized) ---"
        staging_compose_sanitize_log <"$compose_log" | tail -n 40
    fi
}