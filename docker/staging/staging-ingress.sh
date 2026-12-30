#!/usr/bin/env bash
# NexShape staging 1 — ingresso HTTPS (Traefik dinâmico + rede Docker).
# NÃO altera coolify.yaml, default_redirect_503.yaml nem acme.json.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEMPLATE="${REPO_ROOT}/docker/traefik/nexshape-staging.yaml.template"
VALIDATOR="${REPO_ROOT}/docker/staging/validate-traefik-dynamic.py"
# shellcheck source=docker/staging/staging-ingress-lib.sh
. "$(dirname "$0")/staging-ingress-lib.sh"

VPS_DYNAMIC_DIR="${NEXSHAPE_TRAEFIK_DYNAMIC_DIR:-/data/coolify/proxy/dynamic}"
VPS_DYNAMIC_FILE="${VPS_DYNAMIC_DIR}/nexshape-staging.yaml"
export NEXSHAPE_TRAEFIK_DYNAMIC_FILE="$VPS_DYNAMIC_FILE"

usage() {
    cat <<'EOF'
Uso: docker/staging/staging-ingress.sh <comando>

Comandos:
  validate-template        Valida template versionado
  validate-installed       Valida dynamic/ instalado na VPS
  install                  Copia template → dynamic/
  rollback-traefik         Remove só nexshape-staging.yaml (não toca noutros dynamic)
  prepare-network          Cria rede internal (idempotente)
  connect-proxy            Liga Traefik à rede ingress (idempotente)
  disconnect-proxy         Desliga Traefik da rede ingress (rollback controlado)
  validate-network-members Recusa containers não autorizados na ingress
  diagnose                 Estado rede/proxy/rota dinâmica
  ensure-proxy-network     Alias: connect-proxy + validate-network-members
  reconcile-proxy          Mesmo que staging-proxy-network-reconcile.sh

Persistência após recriação do coolify-proxy:
  cron: docker/staging/staging-proxy-network-reconcile.sh

Variáveis:
  NEXSHAPE_TRAEFIK_DYNAMIC_DIR
  NEXSHAPE_STAGING_INGRESS_NETWORK
  NEXSHAPE_COOLIFY_PROXY_CONTAINER
EOF
}

require_template() {
    [ -f "$TEMPLATE" ] || { echo "FATAL: $TEMPLATE" >&2; exit 1; }
}

run_validator() {
    command -v python3 >/dev/null 2>&1 || { echo "FATAL: python3" >&2; exit 1; }
    python3 "$VALIDATOR" "$1"
}

cmd_validate_template() { require_template; run_validator "$TEMPLATE"; }

cmd_validate_installed() {
    [ -f "$VPS_DYNAMIC_FILE" ] || { echo "FATAL: não instalado: $VPS_DYNAMIC_FILE" >&2; exit 1; }
    run_validator "$VPS_DYNAMIC_FILE"
}

cmd_install() {
    require_template
    run_validator "$TEMPLATE"
    mkdir -p "$VPS_DYNAMIC_DIR"
    if [ -f "$VPS_DYNAMIC_FILE" ]; then
        cp -a "$VPS_DYNAMIC_FILE" "${VPS_DYNAMIC_FILE}.bak.$(date +%Y%m%d%H%M%S)"
    fi
    cp -a "$TEMPLATE" "$VPS_DYNAMIC_FILE"
    chmod 600 "$VPS_DYNAMIC_FILE"
    echo "OK: $VPS_DYNAMIC_FILE"
}

cmd_rollback_traefik() {
    if [ -f "$VPS_DYNAMIC_FILE" ]; then
        rm -f "$VPS_DYNAMIC_FILE"
        echo "OK: removido $VPS_DYNAMIC_FILE"
    else
        echo "SKIP: já ausente"
    fi
}

cmd_prepare_network() { ingress_prepare_network; }

cmd_connect_proxy() {
    [ -n "${COOLIFY_PROXY_CONTAINER:-}" ] || COOLIFY_PROXY_CONTAINER="$(ingress_discover_proxy_container || true)"
    [ -n "${COOLIFY_PROXY_CONTAINER:-}" ] || { echo "FATAL: NEXSHAPE_COOLIFY_PROXY_CONTAINER" >&2; exit 1; }
    export COOLIFY_PROXY_CONTAINER
    ingress_connect_proxy
}

cmd_disconnect_proxy() { ingress_disconnect_proxy; }
cmd_validate_network_members() { ingress_validate_network_members; }
cmd_diagnose() { ingress_diagnose; }
cmd_ensure_proxy_network() { cmd_connect_proxy; ingress_validate_network_members; }

cmd_reconcile_proxy() {
    bash "$(dirname "$0")/staging-proxy-network-reconcile.sh"
}

main() {
    case "${1:-}" in
        validate-template) cmd_validate_template ;;
        validate-installed) cmd_validate_installed ;;
        install) cmd_install ;;
        rollback-traefik) cmd_rollback_traefik ;;
        prepare-network) cmd_prepare_network ;;
        connect-proxy) cmd_connect_proxy ;;
        disconnect-proxy) cmd_disconnect_proxy ;;
        validate-network-members) cmd_validate_network_members ;;
        diagnose) cmd_diagnose ;;
        ensure-proxy-network) cmd_ensure_proxy_network ;;
        reconcile-proxy) cmd_reconcile_proxy ;;
        ""|-h|--help) usage ;;
        *) echo "Comando desconhecido: $1" >&2; usage >&2; exit 1 ;;
    esac
}

main "$@"