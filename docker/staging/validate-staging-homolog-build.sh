#!/usr/bin/env bash
# Valida imagens PHP+Web da homolog HTTPS (manifests, Vite/Reverb, ausência de localhost público).
# Usa caminhos absolutos e --entrypoint sh (nginx sem WORKDIR; PHP evita bootstrap APP_KEY/DB).
set -euo pipefail

PHP_IMAGE="${1:?uso: validate-staging-homolog-build.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_HOST="${VITE_REVERB_HOST:-$HOMOLOG_HOST}"
VITE_REVERB_PORT="${VITE_REVERB_PORT:-443}"
VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME:-https}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:-}"

APP_ROOT="/var/www/html"
MANIFEST="${APP_ROOT}/public/build/manifest.json"
ASSETS_DIR="${APP_ROOT}/public/build/assets"

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

require_local_image() {
    local name="$1"
    if ! docker image inspect "$name" >/dev/null 2>&1; then
        fail "imagem Docker inexistente localmente: ${name}"
    fi
}

# Executa shell no container sem passar pelo docker-entrypoint.sh do PHP (APP_KEY/MySQL).
img_sh() {
    local image="$1"
    local script="$2"
    docker run --rm --entrypoint sh "$image" -c "$script"
}

sha256_in_image() {
    local image="$1"
    local path="$2"
    img_sh "$image" "if [ ! -f '$path' ]; then exit 2; fi; sha256sum '$path' | awk '{print \$1}'"
}

resolve_echo_asset_rel() {
    img_sh "$WEB_IMAGE" "
        set -eu
        if [ ! -f '$MANIFEST' ]; then
            exit 2
        fi
        line=\$(grep -F 'resources/js/echo.js' '$MANIFEST' | head -1 || true)
        if [ -z \"\$line\" ]; then
            exit 3
        fi
        echo \"\$line\" | sed -n 's/.*\"file\":\"\\([^\"]*\\)\".*/\\1/p' | head -1
    "
}

require_local_image "$PHP_IMAGE"
require_local_image "$WEB_IMAGE"

echo "==> Labels / CODE_SHA"
docker inspect "$PHP_IMAGE" --format 'PHP version={{index .Config.Labels "org.opencontainers.image.version"}}'
docker inspect "$WEB_IMAGE" --format 'WEB version={{index .Config.Labels "org.opencontainers.image.version"}}'

echo "==> Manifest build (web) ${MANIFEST}"
if ! img_sh "$WEB_IMAGE" "ls -la '$MANIFEST' && head -c 400 '$MANIFEST'"; then
    fail "manifest ausente ou ilegível na imagem web: ${MANIFEST}"
fi

echo "==> Hash manifest aplicação (comparação PHP vs Web — deve coincidir)"
set +e
php_hash="$(sha256_in_image "$PHP_IMAGE" "$MANIFEST" 2>/dev/null)"
php_rc=$?
web_hash="$(sha256_in_image "$WEB_IMAGE" "$MANIFEST" 2>/dev/null)"
web_rc=$?
set -e
if [ "$php_rc" -ne 0 ] || [ "$web_rc" -ne 0 ] || [ -z "$php_hash" ] || [ -z "$web_hash" ]; then
    fail "manifest ausente numa das imagens (${MANIFEST}); php_rc=${php_rc} web_rc=${web_rc}"
fi
if [ "$php_hash" != "$web_hash" ]; then
    fail "manifest PHP (${php_hash}) ≠ Web (${web_hash})"
fi
echo "manifest sha256: ${php_hash}"

echo "==> VITE / Reverb no bundle (host, porta, esquema, chave pública)"
set +e
echo_asset_rel="$(resolve_echo_asset_rel 2>/dev/null)"
echo_rc=$?
set -e
if [ "$echo_rc" -ne 0 ] || [ -z "$echo_asset_rel" ]; then
    fail "não foi possível resolver assets do echo.js no manifest (rc=${echo_rc})"
fi
echo_asset="${APP_ROOT}/public/build/${echo_asset_rel}"
echo "echo bundle: ${echo_asset_rel}"

host_hit="$(img_sh "$WEB_IMAGE" "grep -F '${VITE_REVERB_HOST}' '${ASSETS_DIR}'/*.js 2>/dev/null | head -1" || true)"
if [ -z "$host_hit" ]; then
    fail "VITE_REVERB_HOST ausente nos assets (${VITE_REVERB_HOST}); cwd da imagem web não é ${APP_ROOT} — use caminhos absolutos"
fi

port_hit="$(img_sh "$WEB_IMAGE" "grep -F '${VITE_REVERB_PORT}' '$echo_asset' 2>/dev/null | head -1" || true)"
if [ -z "$port_hit" ]; then
    fail "VITE_REVERB_PORT=${VITE_REVERB_PORT} ausente em ${echo_asset_rel}"
fi

case "$VITE_REVERB_SCHEME" in
    https)
        if ! img_sh "$WEB_IMAGE" "grep -Eq 'forceTLS:!0|forceTLS:true' '$echo_asset' 2>/dev/null"; then
            fail "VITE_REVERB_SCHEME=https mas forceTLS não está ativo em ${echo_asset_rel}"
        fi
        ;;
    http)
        if img_sh "$WEB_IMAGE" "grep -Eq 'forceTLS:!0|forceTLS:true' '$echo_asset' 2>/dev/null"; then
            fail "VITE_REVERB_SCHEME=http mas forceTLS está ativo em ${echo_asset_rel}"
        fi
        ;;
    *)
        fail "VITE_REVERB_SCHEME inválido: ${VITE_REVERB_SCHEME} (esperado http ou https)"
        ;;
esac

if [ -n "$VITE_REVERB_APP_KEY" ]; then
    if ! img_sh "$WEB_IMAGE" "grep -Fq '${VITE_REVERB_APP_KEY}' '$echo_asset' 2>/dev/null"; then
        fail "VITE_REVERB_APP_KEY (pública) ausente em ${echo_asset_rel}"
    fi
    echo "VITE_REVERB_APP_KEY: presente no bundle"
else
    echo "SKIP VITE_REVERB_APP_KEY (defina no env para exigir chave no bundle)"
fi
echo "Reverb: host=${VITE_REVERB_HOST} port=${VITE_REVERB_PORT} scheme=${VITE_REVERB_SCHEME}"

echo "==> Ausência de endpoints públicos localhost no build"
bad="$(img_sh "$WEB_IMAGE" "grep -El '127\\.0\\.0\\.1|localhost' '${ASSETS_DIR}'/*.js 2>/dev/null | head -5" || true)"
if [ -n "$bad" ]; then
    echo "FATAL: referências loopback no bundle:" >&2
    echo "$bad" >&2
    exit 1
fi

echo "OK: validate-staging-homolog-build"