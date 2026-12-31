#!/usr/bin/env bash
# Funções partilhadas staging-ingress.sh e staging-proxy-network-reconcile.sh

INGRESS_NETWORK="${NEXSHAPE_STAGING_INGRESS_NETWORK:-nexshape-staging-1-ingress}"
COOLIFY_PROXY_CONTAINER="${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-}"
# ING-001: projeto Compose canónico — não depender de NEXSHAPE_STAGING_PROJECT no shell.
STAGING_COMPOSE_PROJECT="${STAGING_COMPOSE_PROJECT_NAME:-nexshape-staging-1}"

# Containers autorizados na rede ingress (suffix match no nome Docker).
INGRESS_ALLOWED_SUFFIXES=(
    "-web-"
    "-reverb-"
    "coolify-proxy"
    "traefik"
)

ingress_discover_proxy_container() {
    local name
    if [ -n "${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-}" ]; then
        if docker ps --format '{{.Names}}' | grep -qx "$NEXSHAPE_COOLIFY_PROXY_CONTAINER"; then
            echo "$NEXSHAPE_COOLIFY_PROXY_CONTAINER"
            return 0
        fi
        echo "FATAL: NEXSHAPE_COOLIFY_PROXY_CONTAINER=${NEXSHAPE_COOLIFY_PROXY_CONTAINER} não está em execução" >&2
        return 1
    fi
    for name in coolify-proxy traefik; do
        if docker ps --format '{{.Names}}' | grep -qx "$name"; then
            echo "$name"
            return 0
        fi
    done
    docker ps --format '{{.Names}}' | grep -E 'coolify.*proxy|proxy.*traefik' | head -n1
}

ingress_prepare_network() {
    if docker network inspect "$INGRESS_NETWORK" >/dev/null 2>&1; then
        echo "OK: rede $INGRESS_NETWORK existe"
        return 0
    fi
    docker network create --internal --driver bridge "$INGRESS_NETWORK"
    echo "OK: rede $INGRESS_NETWORK criada"
}

ingress_proxy_connected() {
    local proxy="${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-${COOLIFY_PROXY_CONTAINER:-}}"
    if [ -z "$proxy" ]; then
        proxy="$(ingress_discover_proxy_container || true)"
    fi
    [ -n "$proxy" ] || return 1
    docker inspect "$proxy" --format '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' 2>/dev/null \
        | tr ' ' '\n' | grep -qx "$INGRESS_NETWORK"
}

ingress_connect_proxy() {
    local proxy="${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-${COOLIFY_PROXY_CONTAINER:-}}"
    if [ -z "$proxy" ]; then
        proxy="$(ingress_discover_proxy_container)" || {
            echo "FATAL: defina NEXSHAPE_COOLIFY_PROXY_CONTAINER" >&2
            return 1
        }
    fi
    export NEXSHAPE_COOLIFY_PROXY_CONTAINER="$proxy"
    COOLIFY_PROXY_CONTAINER="$proxy"
    ingress_prepare_network
    if ingress_proxy_connected; then
        echo "OK: $proxy já ligado"
        return 0
    fi
    docker network connect "$INGRESS_NETWORK" "$proxy"
    echo "OK: $proxy ligado a $INGRESS_NETWORK"
}

ingress_disconnect_proxy() {
    local proxy="${NEXSHAPE_COOLIFY_PROXY_CONTAINER:-${COOLIFY_PROXY_CONTAINER:-}}"
    if [ -z "$proxy" ]; then
        proxy="$(ingress_discover_proxy_container || true)"
    fi
    [ -n "$proxy" ] || { echo "SKIP: proxy não identificado"; return 0; }
    if ! ingress_proxy_connected; then
        echo "SKIP: $proxy não está em $INGRESS_NETWORK"
        return 0
    fi
    docker network disconnect "$INGRESS_NETWORK" "$proxy" || true
    echo "OK: $proxy desligado de $INGRESS_NETWORK"
}

ingress_validate_network_members() {
    local quiet="${1:-}"
    local bad=0
    local ids name
    ids="$(docker network inspect "$INGRESS_NETWORK" --format '{{range $k,$v := .Containers}}{{$v.Name}} {{end}}' 2>/dev/null || true)"
    for name in $ids; do
        [ -n "$name" ] || continue
        local ok=0 suffix
        for suffix in "${INGRESS_ALLOWED_SUFFIXES[@]}"; do
            if [[ "$name" == *"$suffix"* ]] || [[ "$name" == "$suffix" ]]; then
                ok=1
                break
            fi
        done
        if [ "$ok" -eq 0 ]; then
            echo "FATAL: container não autorizado na rede ingress: $name" >&2
            bad=1
        fi
    done
    # Staging web/reverb devem estar presentes quando stack ingress ativa
    local running
    running="$(docker ps --format '{{.Names}}' | grep -E "^${STAGING_COMPOSE_PROJECT}-(web|reverb)-" || true)"
    if [ -n "$running" ]; then
        for name in $running; do
            if ! echo "$ids" | grep -q "$name"; then
                echo "FATAL: $name em execução mas ausente de $INGRESS_NETWORK" >&2
                bad=1
            fi
        done
    fi
  if [ "$bad" -ne 0 ]; then
        return 1
    fi
    [ "$quiet" = "--quiet" ] || echo "OK: participantes da rede ingress"
}

ingress_diagnose() {
    echo "=== NexShape staging ingress diagnose ==="
    echo "Rede: $INGRESS_NETWORK"
    if docker network inspect "$INGRESS_NETWORK" >/dev/null 2>&1; then
        docker network inspect "$INGRESS_NETWORK" --format 'Internal={{.Internal}} Containers={{len .Containers}}'
        docker network inspect "$INGRESS_NETWORK" --format '{{range $k,$v := .Containers}}  - {{$v.Name}} ({{$v.IPv4Address}}){{"\n"}}{{end}}'
    else
        echo "MISSING: rede $INGRESS_NETWORK"
    fi
    local proxy
    proxy="$(ingress_discover_proxy_container || echo "<não encontrado>")"
    echo "Proxy candidato: $proxy"
    if [ "$proxy" != "<não encontrado>" ]; then
        if ingress_proxy_connected; then
            echo "Proxy↔ingress: CONNECTED"
        else
            echo "Proxy↔ingress: DISCONNECTED (502 HTTPS provável)"
        fi
    fi
    docker ps --filter "name=${STAGING_COMPOSE_PROJECT}-" --format 'table {{.Names}}\t{{.Status}}' 2>/dev/null || true
    if [ -f "${NEXSHAPE_TRAEFIK_DYNAMIC_FILE:-/data/coolify/proxy/dynamic/nexshape-staging.yaml}" ]; then
        echo "Dynamic route: PRESENT"
    else
        echo "Dynamic route: ABSENT"
    fi
}