#!/usr/bin/env bash
# Reconcilia a ligação coolify-proxy ↔ nexshape-staging-1-ingress após recriação do Traefik.
# Idempotente — adequado a cron (ex.: */5 * * * * root /caminho/NexShape/docker/staging/staging-proxy-network-reconcile.sh).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=docker/staging/staging-ingress-lib.sh
source "${SCRIPT_DIR}/staging-ingress-lib.sh"

INGRESS_NETWORK="${NEXSHAPE_STAGING_INGRESS_NETWORK:-nexshape-staging-1-ingress}"
PROXY_CONTAINER="${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-}"
LOG_TAG="${NEXSHAPE_RECONCILE_LOG:-/var/log/nexshape-staging-proxy-reconcile.log}"

log() {
    local line="[$(date -Iseconds 2>/dev/null || date)] $*"
    echo "$line"
    if [ -w "$(dirname "$LOG_TAG")" ] 2>/dev/null; then
        echo "$line" >>"$LOG_TAG"
    fi
}

resolve_proxy_container() {
    if [ -n "$PROXY_CONTAINER" ]; then
        echo "$PROXY_CONTAINER"
        return 0
    fi
    ingress_discover_proxy_container
}

main() {
    local proxy
    proxy="$(resolve_proxy_container)" || {
        log "FATAL: container Traefik não encontrado — defina NEXSHAPE_COOLIFY_PROXY_CONTAINER"
        exit 1
    }
    export NEXSHAPE_COOLIFY_PROXY_CONTAINER="$proxy"
    COOLIFY_PROXY_CONTAINER="$proxy"
    STAGING_COMPOSE_PROJECT_NAME="${STAGING_COMPOSE_PROJECT_NAME:-nexshape-staging-1}"
    export STAGING_COMPOSE_PROJECT_NAME
    ingress_prepare_network >/dev/null

    if ingress_proxy_connected; then
        log "OK: ${proxy} já ligado a ${INGRESS_NETWORK}"
        ingress_validate_network_members --quiet && log "OK: participantes da rede ingress autorizados"
        exit 0
    fi

    log "WARN: ${proxy} desligado de ${INGRESS_NETWORK} — reconectando"
    ingress_connect_proxy
    ingress_validate_network_members --quiet
    log "OK: reconexão concluída"
}

main "$@"