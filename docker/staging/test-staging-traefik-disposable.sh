#!/usr/bin/env bash
# Testes HTTP reais com Traefik descartável (não substitui homolog na VPS).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIXTURE="${ROOT}/docker/staging/fixtures/traefik-disposable"
HOST_HDR="homolog-nexshape.paivatech.com.br"
AUTH_DIR="${FIXTURE}/auth"
VALID_USER="homolog_tester"
VALID_PASS="test_valid_secret_32chars_xx"

require_docker() {
    docker info >/dev/null 2>&1 || { echo "FATAL: Docker indisponível" >&2; exit 1; }
}

prepare_auth() {
    mkdir -p "$AUTH_DIR"
    if command -v htpasswd >/dev/null 2>&1; then
        htpasswd -cb "${AUTH_DIR}/htpasswd" "$VALID_USER" "$VALID_PASS" >/dev/null
    elif docker run --rm httpd:2.4-alpine htpasswd -nbB "$VALID_USER" "$VALID_PASS" \
        | sed 's/^[^:]+://' >"${AUTH_DIR}/htpasswd"; then
        :
    else
        echo "FATAL: htpasswd não disponível" >&2
        exit 1
    fi
    chmod 600 "${AUTH_DIR}/htpasswd"
}

curl_http() {
    curl -sS -o /dev/null -w "%{http_code}" "$@"
}

tear_down() {
    docker compose -f "${FIXTURE}/docker-compose.yml" down -v --remove-orphans >/dev/null 2>&1 || true
}

trap tear_down EXIT

require_docker
prepare_auth

echo "==> Subindo Traefik descartável"
docker compose -f "${FIXTURE}/docker-compose.yml" up -d --wait

wait_port() {
    local i
    for i in $(seq 1 30); do
        if curl -sS -o /dev/null --connect-timeout 1 "http://127.0.0.1:18080/" 2>/dev/null; then
            return 0
        fi
        sleep 1
    done
    echo "FATAL: Traefik não publicou 18080" >&2
    docker compose -f "${FIXTURE}/docker-compose.yml" ps >&2 || true
    docker compose -f "${FIXTURE}/docker-compose.yml" logs traefik >&2 || true
    return 1
}
wait_port

echo "==> HTTP → HTTPS redirect"
code="$(curl_http -H "Host: ${HOST_HDR}" "http://127.0.0.1:18080/up")"
[ "$code" = "301" ] || [ "$code" = "308" ] || [ "$code" = "302" ] || {
    echo "FATAL: redirect esperado, got $code" >&2
    exit 1
}

echo "==> HTTPS sem credencial → 401"
code="$(curl_http -k -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/up")"
[ "$code" = "401" ] || { echo "FATAL: esperado 401, got $code" >&2; exit 1; }

echo "==> HTTPS credencial inválida → 401"
code="$(curl_http -k -u "${VALID_USER}:wrong" -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/up")"
[ "$code" = "401" ] || { echo "FATAL: esperado 401, got $code" >&2; exit 1; }

echo "==> HTTPS credencial válida → 200"
code="$(curl_http -k -u "${VALID_USER}:${VALID_PASS}" -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/up")"
[ "$code" = "200" ] || { echo "FATAL: esperado 200, got $code" >&2; exit 1; }

echo "==> Authorization não repassado ao backend"
body="$(curl -sk -u "${VALID_USER}:${VALID_PASS}" -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/headers")"
echo "$body" | grep -qi 'Authorization' && {
    echo "FATAL: backend recebeu Authorization" >&2
    echo "$body" >&2
    exit 1
}
echo OK removeHeader

echo "==> Reverb path /app/ → backend mock-reverb (python http.server pode responder 404)"
code="$(curl_http -k -u "${VALID_USER}:${VALID_PASS}" -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/app/test-key")"
if [ "$code" = "401" ] || [ "$code" = "502" ] || [ "$code" = "503" ]; then
    echo "FATAL: /app/ não chegou ao reverb, got $code" >&2
    exit 1
fi

echo "==> /app-banner não capturado pelo router Reverb (vai para web)"
code="$(curl_http -k -u "${VALID_USER}:${VALID_PASS}" -H "Host: ${HOST_HDR}" "https://127.0.0.1:18443/app-banner")"
[ "$code" = "200" ] || { echo "FATAL: /app-banner, got $code" >&2; exit 1; }

echo "==> Desconexão simulada + reconcile (recreate coolify-proxy)"
proxy_name="$(docker compose -f "${FIXTURE}/docker-compose.yml" ps --format '{{.Name}}' traefik | head -n1)"
docker network disconnect nexshape-staging-1-ingress-disposable "$proxy_name" 2>/dev/null || true
export NEXSHAPE_COOLIFY_PROXY_CONTAINER="$proxy_name"
export NEXSHAPE_STAGING_INGRESS_NETWORK="nexshape-staging-1-ingress-disposable"
bash "${ROOT}/docker/staging/staging-proxy-network-reconcile.sh"

echo "OK: test-staging-traefik-disposable.sh"