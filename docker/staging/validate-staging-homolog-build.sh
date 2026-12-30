#!/usr/bin/env bash
# Valida imagens PHP+Web da homolog HTTPS (manifests, Vite/Reverb, ausência de localhost público).
# Inspeção offline: --network none + --entrypoint sh (sem bootstrap PHP; nginx sem WORKDIR).
set -euo pipefail

PHP_IMAGE="${1:?uso: validate-staging-homolog-build.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PY_LIB="${SCRIPT_DIR}/homolog_validate_lib.py"

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_HOST="${VITE_REVERB_HOST:-$HOMOLOG_HOST}"
VITE_REVERB_PORT="${VITE_REVERB_PORT:-443}"
VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME:-https}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:-}"

# Pin opcional (tags staging-https-1 — §9.1 STAGING_HTTPS_TRAEFIK.md).
NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256="${NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256:-}"
NEXSHAPE_EXPECT_APP_MANIFEST_SHA256="${NEXSHAPE_EXPECT_APP_MANIFEST_SHA256:-}"
NEXSHAPE_EXPECT_ECHO_ASSET_SHA256="${NEXSHAPE_EXPECT_ECHO_ASSET_SHA256:-}"

APP_ROOT="/var/www/html"
# Manifest Vite (build): mapeamento entrada → assets/*.js
MANIFEST_VITE_BUILD="${APP_ROOT}/public/build/manifest.json"
# Manifest PWA / aplicação (não confundir com o Vite)
MANIFEST_PWA="${APP_ROOT}/public/manifest.json"
# Opcional — metadado interno do Vite (não substitui MANIFEST_VITE_BUILD)
MANIFEST_VITE_META="${APP_ROOT}/public/build/.vite/manifest.json"
BUILD_DIR="${APP_ROOT}/public/build"
ASSETS_DIR="${APP_ROOT}/public/build/assets"

fail() {
    echo "FATAL: $*" >&2
    exit 1
}

operational_fail() {
    local context="$1"
    local rc="$2"
    fail "${context}: falha operacional Docker (exit=${rc})"
}

require_cmd() {
    local cmd="$1"
    if ! command -v "$cmd" >/dev/null 2>&1; then
        fail "ferramenta obrigatória ausente no host: ${cmd} (instale Python 3 ou jq)"
    fi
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

# Lê ficheiro texto da imagem; exit 2 = ausente.
read_file_from_image() {
    local image="$1"
    local path="$2"
    img_sh "$image" "
        set -eu
        if [ ! -f '$path' ]; then
            echo 'FATAL: ficheiro ausente na imagem: $path' >&2
            exit 2
        fi
        cat '$path'
    "
}

sha256_file_in_image() {
    local image="$1"
    local path="$2"
    img_sh "$image" "
        set -eu
        if [ ! -f '$path' ]; then
            echo 'FATAL: ficheiro ausente na imagem: $path' >&2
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

compare_manifest_between_images() {
    local label="$1"
    local path="$2"
    local expect_var="${3:-}"

    echo "==> ${label} (${path})"
    local php_hash web_hash php_rc web_rc
    set +e
    php_hash="$(sha256_file_in_image "$PHP_IMAGE" "$path")"
    php_rc=$?
    web_hash="$(sha256_file_in_image "$WEB_IMAGE" "$path")"
    web_rc=$?
    set -e
    if [ "$php_rc" -ne 0 ]; then
        if [ "$php_rc" -eq 2 ]; then
            fail "${label} ausente na imagem PHP: ${path}"
        fi
        operational_fail "${label} na imagem PHP" "$php_rc"
    fi
    if [ "$web_rc" -ne 0 ]; then
        if [ "$web_rc" -eq 2 ]; then
            fail "${label} ausente na imagem web: ${path}"
        fi
        operational_fail "${label} na imagem web" "$web_rc"
    fi
    if [ "$php_hash" != "$web_hash" ]; then
        fail "${label}: hash PHP (${php_hash}) ≠ Web (${web_hash})"
    fi
    echo "${label} sha256: ${php_hash}"
    if [ -n "$expect_var" ]; then
        # shellcheck disable=SC2154
        assert_expected_sha "$label" "$php_hash" "${!expect_var}"
    fi
}

optional_manifest_meta() {
    echo "==> Manifest Vite meta (opcional ${MANIFEST_VITE_META})"
    local php_hash="" web_hash="" php_rc=0 web_rc=0
    set +e
    php_hash="$(sha256_file_in_image "$PHP_IMAGE" "$MANIFEST_VITE_META" 2>/dev/null)"
    php_rc=$?
    web_hash="$(sha256_file_in_image "$WEB_IMAGE" "$MANIFEST_VITE_META" 2>/dev/null)"
    web_rc=$?
    set -e

    if [ "$php_rc" -eq 0 ] && [ "$web_rc" -eq 0 ]; then
        if [ "$php_hash" != "$web_hash" ]; then
            fail "manifest Vite meta PHP (${php_hash}) ≠ Web (${web_hash})"
        fi
        echo "manifest Vite meta sha256: ${php_hash}"
        return 0
    fi
    if [ "$php_rc" -eq 0 ] && [ "$web_rc" -ne 0 ]; then
        operational_fail "manifest Vite meta na imagem web" "$web_rc"
    fi
    if [ "$php_rc" -ne 0 ] && [ "$web_rc" -eq 0 ]; then
        fail "manifest Vite meta presente na web mas ausente no PHP"
    fi
    if [ "$php_rc" -ne 2 ] && [ "$php_rc" -ne 0 ]; then
        operational_fail "manifest Vite meta na imagem PHP" "$php_rc"
    fi
    if [ "$web_rc" -ne 2 ] && [ "$web_rc" -ne 0 ]; then
        operational_fail "manifest Vite meta na imagem web" "$web_rc"
    fi
    echo "SKIP manifest Vite meta (ausente nas imagens — normal em alguns builds)"
}

validate_manifest_assets_parity() {
    local manifest_json="$1"
    local rel path
    while IFS= read -r rel; do
        [ -z "$rel" ] && continue
        path="${BUILD_DIR}/${rel}"
        local php_hash web_hash
        set +e
        php_hash="$(sha256_file_in_image "$PHP_IMAGE" "$path")"
        php_rc=$?
        web_hash="$(sha256_file_in_image "$WEB_IMAGE" "$path")"
        web_rc=$?
        set -e
        if [ "$php_rc" -ne 0 ]; then
            fail "asset do manifest ausente no PHP: ${rel}"
        fi
        if [ "$web_rc" -ne 0 ]; then
            fail "asset do manifest ausente na web: ${rel}"
        fi
        if [ "$php_hash" != "$web_hash" ]; then
            fail "asset ${rel}: hash PHP (${php_hash}) ≠ Web (${web_hash})"
        fi
    done < <(printf '%s' "$manifest_json" | python3 "$PY_LIB" list-assets)
}

require_cmd python3
if [ ! -f "$PY_LIB" ]; then
    fail "biblioteca Python ausente: ${PY_LIB}"
fi

require_local_image "$PHP_IMAGE"
require_local_image "$WEB_IMAGE"

echo "==> Labels / CODE_SHA"
docker inspect "$PHP_IMAGE" --format 'PHP version={{index .Config.Labels "org.opencontainers.image.version"}}'
docker inspect "$WEB_IMAGE" --format 'WEB version={{index .Config.Labels "org.opencontainers.image.version"}}'

compare_manifest_between_images \
    "manifest Vite (build)" \
    "$MANIFEST_VITE_BUILD" \
    NEXSHAPE_EXPECT_VITE_MANIFEST_SHA256

compare_manifest_between_images \
    "manifest PWA (aplicação)" \
    "$MANIFEST_PWA" \
    NEXSHAPE_EXPECT_APP_MANIFEST_SHA256

optional_manifest_meta

echo "==> Assets referenciados no manifest Vite (paridade PHP/Web)"
set +e
vite_manifest_json="$(read_file_from_image "$WEB_IMAGE" "$MANIFEST_VITE_BUILD")"
vite_read_rc=$?
set -e
if [ "$vite_read_rc" -ne 0 ]; then
    if [ "$vite_read_rc" -eq 2 ]; then
        fail "manifest Vite ausente na imagem web: ${MANIFEST_VITE_BUILD}"
    fi
    operational_fail "ler manifest Vite na imagem web" "$vite_read_rc"
fi
validate_manifest_assets_parity "$vite_manifest_json"

echo "==> VITE / Reverb no bundle echo (host, portas, TLS, chave pública)"
echo_asset_rel="$(printf '%s' "$vite_manifest_json" | python3 "$PY_LIB" echo-file)" || {
    rc=$?
    case "$rc" in
        3) fail "manifest Vite: entrada resources/js/echo.js ausente" ;;
        4) fail "manifest Vite: campo file inválido para echo.js" ;;
        5) fail "manifest Vite: JSON inválido" ;;
        12) fail "manifest Vite: caminho file inseguro para echo.js" ;;
        *) operational_fail "interpretar manifest Vite (python)" "$rc" ;;
    esac
}
echo_asset="${BUILD_DIR}/${echo_asset_rel}"
echo "echo bundle: ${echo_asset_rel}"

set +e
echo_hash_web="$(sha256_file_in_image "$WEB_IMAGE" "$echo_asset")"
web_echo_rc=$?
echo_hash_php="$(sha256_file_in_image "$PHP_IMAGE" "$echo_asset")"
php_echo_rc=$?
set -e
if [ "$web_echo_rc" -ne 0 ]; then
    if [ "$web_echo_rc" -eq 2 ]; then
        fail "asset echo ausente na imagem web: ${echo_asset_rel}"
    fi
    operational_fail "hash echo na imagem web" "$web_echo_rc"
fi
if [ "$php_echo_rc" -ne 0 ]; then
    if [ "$php_echo_rc" -eq 2 ]; then
        fail "asset echo ausente na imagem PHP: ${echo_asset_rel}"
    fi
    operational_fail "hash echo na imagem PHP" "$php_echo_rc"
fi
if [ "$echo_hash_php" != "$echo_hash_web" ]; then
    fail "echo asset PHP (${echo_hash_php}) ≠ Web (${echo_hash_web})"
fi
echo "echo asset sha256: ${echo_hash_web}"
assert_expected_sha "echo asset" "$echo_hash_web" "$NEXSHAPE_EXPECT_ECHO_ASSET_SHA256"

echo_bundle="$(read_file_from_image "$WEB_IMAGE" "$echo_asset")" ||
    operational_fail "ler bundle echo na imagem web" "$?"

set +e
printf '%s' "$echo_bundle" | python3 "$PY_LIB" reverb-bundle \
    --ws-host "$VITE_REVERB_HOST" \
    --ws-port "$VITE_REVERB_PORT" \
    --scheme "$VITE_REVERB_SCHEME" \
    --app-key "$VITE_REVERB_APP_KEY"
reverb_rc=$?
set -e
if [ "$reverb_rc" -ne 0 ]; then
    case "$reverb_rc" in
        10) fail "VITE_REVERB_HOST ausente no bundle echo (${VITE_REVERB_HOST})" ;;
        11) fail "VITE_REVERB_PORT/wssPort incorretos no bundle echo (esperado ${VITE_REVERB_PORT})" ;;
        13) fail "configuração TLS/transporte WebSocket incompatível com ${VITE_REVERB_SCHEME}" ;;
        14) fail "VITE_REVERB_APP_KEY (pública) ausente no bundle echo" ;;
        *) operational_fail "validar bundle echo (python)" "$reverb_rc" ;;
    esac
fi
if [ -n "$VITE_REVERB_APP_KEY" ]; then
    echo "VITE_REVERB_APP_KEY: presente no bundle echo"
else
    echo "SKIP VITE_REVERB_APP_KEY (defina no env para exigir chave no bundle)"
fi
echo "Reverb: host=${VITE_REVERB_HOST} port=${VITE_REVERB_PORT} scheme=${VITE_REVERB_SCHEME}"

echo "==> Ausência de endpoints públicos loopback no build (assets/*.js)"
asset_js_list="$(img_sh "$WEB_IMAGE" "
    set -eu
    for f in '${ASSETS_DIR}'/*.js; do
        [ -f \"\$f\" ] || continue
        echo \"\${f#'${BUILD_DIR}/'}\"
    done
")" || operational_fail "listar assets JS na imagem web" "$?"

if [ -z "$asset_js_list" ]; then
    fail "nenhum asset *.js em ${ASSETS_DIR} (build Vite ausente ou diretório vazio)"
fi

while IFS= read -r js_rel; do
    [ -z "$js_rel" ] && continue
    js_body="$(read_file_from_image "$WEB_IMAGE" "${BUILD_DIR}/${js_rel}")" ||
        operational_fail "ler ${js_rel} na imagem web" "$?"
    set +e
    printf '%s' "$js_body" | python3 "$PY_LIB" loopback-one --label "$js_rel"
    loop_rc=$?
    set -e
    if [ "$loop_rc" -ne 0 ]; then
        if [ "$loop_rc" -eq 20 ]; then
            fail "referências loopback configuradas como endpoint público no bundle (ver stderr)"
        fi
        operational_fail "varredura loopback em ${js_rel} (python)" "$loop_rc"
    fi
done <<<"$asset_js_list"

echo "OK: validate-staging-homolog-build"