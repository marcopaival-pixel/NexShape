#!/usr/bin/env bash
# Valida imagens PHP+Web da homolog HTTPS (manifests, Vite/Reverb, ausência de localhost público).
# Inspeção offline: --network none + --entrypoint sh (sem bootstrap PHP; nginx sem WORKDIR).
set -euo pipefail

PHP_IMAGE="${1:?uso: validate-staging-homolog-build.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_HOST="${VITE_REVERB_HOST:-$HOMOLOG_HOST}"
VITE_REVERB_PORT="${VITE_REVERB_PORT:-443}"
VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME:-https}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:-}"

# Opcional: pin de evidências documentadas (ex.: tags staging-https-1 na VPS).
NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256="${NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256:-}"
NEXSHAPE_EXPECT_APP_MANIFEST_SHA256="${NEXSHAPE_EXPECT_APP_MANIFEST_SHA256:-}"
NEXSHAPE_EXPECT_ECHO_ASSET_SHA256="${NEXSHAPE_EXPECT_ECHO_ASSET_SHA256:-}"

APP_ROOT="/var/www/html"
MANIFEST_APP="${APP_ROOT}/public/build/manifest.json"
MANIFEST_VITE="${APP_ROOT}/public/build/.vite/manifest.json"
ASSETS_DIR="${APP_ROOT}/public/build/assets"

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

require_local_image() {
    local name="$1"
    local err
    if err="$(docker image inspect "$name" 2>&1)"; then
        return 0
    fi
    fail "imagem Docker inexistente ou ilegível: ${name} — ${err}"
}

# Falha em erro operacional do Docker; propaga exit code do container (validação ≠ 0).
img_sh() {
    local image="$1"
    local script="$2"
    docker run --rm --network none --entrypoint sh "$image" -c "$script"
}

sha256_file_in_image() {
    local image="$1"
    local path="$2"
    img_sh "$image" "
        set -eu
        if [ ! -f '$path' ]; then
            exit 2
        fi
        sha256sum '$path' | awk '{print \$1}'
    "
}

assert_expected_sha() {
    local label="$1"
    local got="$2"
    local expect="$3"
    if [ -z "$expect" ]; then
        return 0
    fi
    if [ "$got" != "$expect" ]; then
        fail "${label}: sha256=${got}, esperado=${expect}"
    fi
    echo "${label}: sha256 confere com expect (${got})"
}

require_local_image "$PHP_IMAGE"
require_local_image "$WEB_IMAGE"

echo "==> Labels / CODE_SHA"
docker inspect "$PHP_IMAGE" --format 'PHP version={{index .Config.Labels "org.opencontainers.image.version"}}'
docker inspect "$WEB_IMAGE" --format 'WEB version={{index .Config.Labels "org.opencontainers.image.version"}}'

echo "==> Manifest aplicação (web) ${MANIFEST_APP}"
if ! img_sh "$WEB_IMAGE" "set -eu; ls -la '$MANIFEST_APP'; head -c 400 '$MANIFEST_APP'"; then
    fail "manifest aplicação ausente ou ilegível na imagem web: ${MANIFEST_APP}"
fi

echo "==> Hash manifest aplicação (PHP vs Web)"
php_hash="$(sha256_file_in_image "$PHP_IMAGE" "$MANIFEST_APP")"
web_hash="$(sha256_file_in_image "$WEB_IMAGE" "$MANIFEST_APP")"
if [ "$php_hash" != "$web_hash" ]; then
    fail "manifest aplicação PHP (${php_hash}) ≠ Web (${web_hash})"
fi
echo "manifest aplicação sha256: ${php_hash}"
assert_expected_sha "manifest aplicação" "$php_hash" "$NEXSHAPE_EXPECT_APP_MANIFEST_SHA256"

echo "==> Hash manifest Vite (quando presente em ${MANIFEST_VITE})"
if vite_php="$(sha256_file_in_image "$PHP_IMAGE" "$MANIFEST_VITE")"; then
    if ! vite_web="$(sha256_file_in_image "$WEB_IMAGE" "$MANIFEST_VITE")"; then
        fail "manifest Vite presente no PHP mas falha na imagem web"
    fi
    if [ "$vite_php" != "$vite_web" ]; then
        fail "manifest Vite PHP (${vite_php}) ≠ Web (${vite_web})"
    fi
    echo "manifest Vite sha256: ${vite_php}"
    assert_expected_sha "manifest Vite" "$vite_php" "$NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256"
elif vite_web="$(sha256_file_in_image "$WEB_IMAGE" "$MANIFEST_VITE")"; then
    fail "manifest Vite presente na imagem web mas ausente no PHP"
else
    if [ -n "$NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256" ]; then
        fail "manifest Vite ausente nas imagens mas NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256 definido"
    fi
    echo "SKIP manifest Vite (ficheiro ausente — ver §9.1 evidências staging-https-1)"
fi

echo "==> VITE / Reverb no bundle (host, porta, esquema, chave pública)"
echo_asset_rel="$(img_sh "$WEB_IMAGE" "
    set -eu
    if [ ! -f '$MANIFEST_APP' ]; then
        exit 2
    fi
    line=\$(grep -F 'resources/js/echo.js' '$MANIFEST_APP' | head -1 || true)
    if [ -z \"\$line\" ]; then
        exit 3
    fi
    rel=\$(echo \"\$line\" | sed -n 's/.*\"file\":\"\\([^\"]*\\)\".*/\\1/p' | head -1)
    if [ -z \"\$rel\" ]; then
        exit 4
    fi
    echo \"\$rel\"
")"
echo_asset="${APP_ROOT}/public/build/${echo_asset_rel}"
echo "echo bundle: ${echo_asset_rel}"

echo_hash_web="$(sha256_file_in_image "$WEB_IMAGE" "$echo_asset")"
if echo_hash_php="$(sha256_file_in_image "$PHP_IMAGE" "$echo_asset")"; then
    if [ "$echo_hash_php" != "$echo_hash_web" ]; then
        fail "echo asset PHP (${echo_hash_php}) ≠ Web (${echo_hash_web})"
    fi
fi
echo "echo asset sha256: ${echo_hash_web}"
assert_expected_sha "echo asset" "$echo_hash_web" "$NEXSHAPE_EXPECT_ECHO_ASSET_SHA256"

host_hit="$(img_sh "$WEB_IMAGE" "
    set -eu
    hit=\$(grep -Fl '${VITE_REVERB_HOST}' '${ASSETS_DIR}'/*.js 2>/dev/null | head -1 || true)
    if [ -z \"\$hit\" ]; then
        exit 10
    fi
    echo \"\$hit\"
")" || {
    rc=$?
    if [ "$rc" -eq 10 ]; then
        fail "VITE_REVERB_HOST ausente nos assets (${VITE_REVERB_HOST})"
    fi
    fail "falha operacional ao procurar host na imagem web (exit=${rc})"
}

img_sh "$WEB_IMAGE" "
    set -eu
    if ! grep -Fq '${VITE_REVERB_PORT}' '$echo_asset' 2>/dev/null; then
        exit 11
    fi
" || {
    rc=$?
    if [ "$rc" -eq 11 ]; then
        fail "VITE_REVERB_PORT=${VITE_REVERB_PORT} ausente em ${echo_asset_rel}"
    fi
    fail "falha operacional ao validar porta Reverb (exit=${rc})"
}

case "$VITE_REVERB_SCHEME" in
    https)
        img_sh "$WEB_IMAGE" "
            set -eu
            grep -Eq 'forceTLS:!0|forceTLS:true' '$echo_asset'
        " || fail "VITE_REVERB_SCHEME=https mas forceTLS não está ativo em ${echo_asset_rel}"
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
    img_sh "$WEB_IMAGE" "
        set -eu
        grep -Fq '${VITE_REVERB_APP_KEY}' '$echo_asset'
    " || fail "VITE_REVERB_APP_KEY (pública) ausente em ${echo_asset_rel}"
    echo "VITE_REVERB_APP_KEY: presente no bundle"
else
    echo "SKIP VITE_REVERB_APP_KEY (defina no env para exigir chave no bundle)"
fi
echo "Reverb: host=${VITE_REVERB_HOST} port=${VITE_REVERB_PORT} scheme=${VITE_REVERB_SCHEME}"

echo "==> Ausência de endpoints públicos localhost no build"
bad="$(img_sh "$WEB_IMAGE" "
    set -eu
    grep -El '127\\.0\\.0\\.1|localhost' '${ASSETS_DIR}'/*.js 2>/dev/null | head -5 || true
")"
if [ -n "$bad" ]; then
    echo "FATAL: referências loopback no bundle:" >&2
    echo "$bad" >&2
    exit 1
fi

echo "OK: validate-staging-homolog-build"