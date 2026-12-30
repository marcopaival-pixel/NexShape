#!/usr/bin/env bash
# Regressão do validador pós-build homolog HTTPS (mock docker + unit Python).
#   bash docker/staging/test-staging-homolog-validate.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VALIDATE="${ROOT}/docker/staging/validate-staging-homolog-build.sh"
FIXTURE="${ROOT}/docker/staging/fixtures/homolog-validate"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> bash -n"
bash -n "$VALIDATE"
echo OK syntax

echo "==> python unit homolog_validate_lib"
python3 "${ROOT}/docker/staging/test_homolog_validate_lib.py"

run_busybox_asset_glob_test() {
    if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
        echo "SKIP: docker indisponível (BusyBox Ash)"
        return 0
    fi
    echo "==> POSIX sh listagem assets (BusyBox Ash, padrão do validador)"
    docker run --rm --entrypoint sh alpine:3.20 -c '
        set -eu
        base=/var/www/html/public/build
        assets="${base}/assets"
        mkdir -p "$assets"
        printf "%s" "//a" >"${assets}/a.js"
        found=0
        for f in "${assets}"/*.js; do
            [ -f "$f" ] || continue
            found=1
            echo "${f#${base}/}"
        done
        [ "$found" -eq 1 ]
    '
    docker run --rm --entrypoint sh alpine:3.20 -c '
        set -eu
        base=/var/www/html/public/build
        assets="${base}/assets"
        mkdir -p "$assets"
        listed=0
        for f in "${assets}"/*.js; do
            [ -f "$f" ] || continue
            listed=1
        done
        [ "$listed" -eq 0 ]
    '
    echo OK busybox ash asset glob
}

run_busybox_asset_glob_test

if [ ! -d "$FIXTURE" ]; then
    echo "FATAL: fixture ausente: $FIXTURE" >&2
    exit 1
fi

install_mock_docker() {
    local inspect_ok="${1:-1}"
    local run_hook="${2:-}"
    cat >"$TMP/docker" <<MOCK
#!/usr/bin/env bash
set -eu
FIXTURE_ROOT="\${NEXSHAPE_VALIDATE_FIXTURE:?}"
INSPECT_OK=${inspect_ok}
RUN_HOOK=${run_hook}

if [ "\${1:-}" = "image" ] && [ "\${2:-}" = "inspect" ]; then
    exit "\$INSPECT_OK"
fi

if [ "\${1:-}" = "inspect" ]; then
    echo "version=mock"
    exit 0
fi

if [ "\${1:-}" != "run" ]; then
    echo "mock docker: comando não suportado: \$*" >&2
    exit 99
fi
shift
entry=""
image=""
network_none=0
while [ \$# -gt 0 ]; do
    case "\$1" in
        --rm) shift ;;
        --network)
            if [ "\$2" = "none" ]; then
                network_none=1
            else
                echo "FATAL mock: esperava --network none, recebeu: \$2" >&2
                exit 97
            fi
            shift 2
            ;;
        --entrypoint)
            entry="\$2"
            shift 2
            ;;
        -c)
            shift
            break
            ;;
        *)
            if [ -z "\$image" ]; then
                image="\$1"
                shift
            else
                shift
            fi
            ;;
    esac
done
script="\${1:-}"
if [ "\$network_none" -ne 1 ]; then
    echo "FATAL mock: --network none obrigatório" >&2
    exit 96
fi
if [ "\$entry" != "sh" ]; then
    echo "FATAL mock: esperava --entrypoint sh, recebeu: \${entry:-<vazio>}" >&2
    exit 98
fi

if [ -n "\$RUN_HOOK" ]; then
    eval "\$RUN_HOOK"
fi

root="\${FIXTURE_ROOT}"
case "\$image" in
    *web*)
        root="\${FIXTURE_ROOT}/web"
        ;;
    *php*)
        root="\${FIXTURE_ROOT}/php"
        ;;
esac

sanitized="\$(printf '%s' "\$script" | sed "s|/var/www/html|\${root}|g")"
eval "\$sanitized"
MOCK
    chmod +x "$TMP/docker"
}

export_path() {
    export NEXSHAPE_VALIDATE_FIXTURE="$1"
    export PATH="$TMP:$PATH"
    export NEXSHAPE_HOMOLOG_HOST="homolog-nexshape.paivatech.com.br"
    export VITE_REVERB_HOST="$NEXSHAPE_HOMOLOG_HOST"
    export VITE_REVERB_PORT="443"
    export VITE_REVERB_SCHEME="https"
    export VITE_REVERB_APP_KEY="test_public_reverb_key"
}

expect_fail() {
    local label="$1"
    shift
    set +e
    "$@" >/dev/null 2>&1
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "FATAL: esperava falha: $label" >&2
        exit 1
    fi
    echo "OK fail-fast: $label (rc=$rc)"
}

clone_fixture() {
    local dest="$1"
    rm -rf "$dest"
    cp -a "$FIXTURE" "$dest"
}

patch_bad_host() {
    local dest="$1"
    printf '%s' 'window.Echo={wsPort:443,wssPort:443,forceTLS:!0,enabledTransports:["wss"]};' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_bad_json() {
    local dest="$1"
    echo '{broken' >"${dest}/web/public/build/manifest.json"
    cp "${dest}/web/public/build/manifest.json" "${dest}/php/public/build/manifest.json"
}

patch_no_file_field() {
    local dest="$1"
    printf '%s\n' \
        '{' \
        '  "resources/js/echo.js": { "src": "resources/js/echo.js", "isDynamicEntry": true }' \
        '}' >"${dest}/web/public/build/manifest.json"
    cp "${dest}/web/public/build/manifest.json" "${dest}/php/public/build/manifest.json"
}

patch_missing_php_echo() {
    rm -f "${1}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_hash_mismatch() {
    printf '%s' 'x' >>"${1}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_bad_port() {
    local dest="$1"
    printf '%s' 'window.Echo=new Echo({broadcaster:"reverb",key:"test_public_reverb_key",wsHost:"homolog-nexshape.paivatech.com.br",wsPort:80,wssPort:80,forceTLS:!0,enabledTransports:["wss"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_bad_tls() {
    local dest="$1"
    printf '%s' 'window.Echo=new Echo({broadcaster:"reverb",key:"test_public_reverb_key",wsHost:"homolog-nexshape.paivatech.com.br",wsPort:443,wssPort:443,forceTLS:!1,enabledTransports:["ws"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_bad_key() {
    local dest="$1"
    printf '%s' 'window.Echo=new Echo({broadcaster:"reverb",key:"wrong",wsHost:"homolog-nexshape.paivatech.com.br",wsPort:443,wssPort:443,forceTLS:!0,enabledTransports:["wss"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_loopback_ws() {
    local dest="$1"
    printf '%s' 'window.Echo=new Echo({broadcaster:"reverb",key:"test_public_reverb_key",wsHost:"127.0.0.1",wsPort:443,wssPort:443,forceTLS:!0,enabledTransports:["wss"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_string_ports_with_pusher_defaults() {
    local dest="$1"
    printf '%s' \
        'var PusherDefaults={wsPort:80,wssPort:443};window.Echo=new Echo({broadcaster:"reverb",key:"test_public_reverb_key",wsHost:"homolog-nexshape.paivatech.com.br",wsPort:"443",wssPort:"443",forceTLS:!0,enabledTransports:["ws","wss"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_port_4430() {
    local dest="$1"
    printf '%s' \
        'window.Echo=new Echo({broadcaster:"reverb",key:"k",wsHost:"homolog-nexshape.paivatech.com.br",wsPort:"4430",wssPort:"4430",forceTLS:!0,enabledTransports:["wss"]});' \
        >"${dest}/web/public/build/assets/echo-homolog-fixture.js"
    cp "${dest}/web/public/build/assets/echo-homolog-fixture.js" \
        "${dest}/php/public/build/assets/echo-homolog-fixture.js"
}

patch_empty_assets_dir() {
    local dest="$1"
    rm -f "${dest}/web/public/build/assets/"*.js
    rm -f "${dest}/php/public/build/assets/"*.js
}

run_fail() {
    local label="$1"
    local dest="$2"
    local patch_fn="$3"
    clone_fixture "$dest"
    "$patch_fn" "$dest"
    install_mock_docker 0
    export_path "$dest"
    expect_fail "$label" \
        bash "$VALIDATE" \
            "nexshape-production-php:alpine-staging-https-1" \
            "nexshape-production-web:staging-https-1"
}

run_ok() {
    clone_fixture "$TMP/fx"
    install_mock_docker 0
    export_path "$TMP/fx"
    bash "$VALIDATE" \
        "nexshape-production-php:alpine-staging-https-1" \
        "nexshape-production-web:staging-https-1"
}

echo "==> mock docker: manifest Vite multilinha + Reverb no echo"
run_ok
echo OK mock pass

run_fail "Reverb host ausente no echo" "$TMP/bad-host" patch_bad_host
run_fail "manifest Vite JSON inválido" "$TMP/bad-json" patch_bad_json
run_fail "campo file ausente no echo" "$TMP/bad-no-file" patch_no_file_field
run_fail "asset echo ausente no PHP" "$TMP/bad-php-echo" patch_missing_php_echo
run_fail "hash echo PHP ≠ Web" "$TMP/bad-hash" patch_hash_mismatch
run_fail "wsPort incorreto" "$TMP/bad-port" patch_bad_port
run_fail "TLS desabilitado com https" "$TMP/bad-tls" patch_bad_tls
run_fail "chave pública incorreta" "$TMP/bad-key" patch_bad_key
run_fail "wsHost loopback no echo" "$TMP/bad-loopback" patch_loopback_ws
run_fail "wsPort 4430 no bloco Reverb" "$TMP/bad-4430" patch_port_4430
run_fail "diretório assets vazio" "$TMP/bad-empty-assets" patch_empty_assets_dir

echo "==> mock docker: portas string + defaults Pusher (deve passar)"
clone_fixture "$TMP/string-ports"
patch_string_ports_with_pusher_defaults "$TMP/string-ports"
install_mock_docker 0
export_path "$TMP/string-ports"
bash "$VALIDATE" \
    "nexshape-production-php:alpine-staging-https-1" \
    "nexshape-production-web:staging-https-1"
echo OK string ports + pusher defaults

echo "==> mock docker: referência legítima localhost em lib (deve passar)"
run_ok
echo OK lib localhost allowlist

echo "==> mock docker: imagem inexistente"
install_mock_docker 1
export_path "$FIXTURE"
expect_fail "docker image inspect" \
    bash "$VALIDATE" "missing:php" "missing:web"

echo "==> mock docker: falha operacional docker run"
install_mock_docker 0 "exit 42"
export_path "$FIXTURE"
expect_fail "docker run operational" \
    bash "$VALIDATE" \
        "nexshape-production-php:alpine-staging-https-1" \
        "nexshape-production-web:staging-https-1"

echo "==> reverb exit code funcional (11) não é falha operacional Docker"
clone_fixture "$TMP/rc11"
patch_bad_port "$TMP/rc11"
install_mock_docker 0
export_path "$TMP/rc11"
set +e
out="$(bash "$VALIDATE" \
    "nexshape-production-php:alpine-staging-https-1" \
    "nexshape-production-web:staging-https-1" 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 0 ]; then
    echo "FATAL: esperava rc≠0 para wsPort incorreto" >&2
    exit 1
fi
if printf '%s' "$out" | grep -q 'falha operacional Docker.*validar bundle echo'; then
    echo "FATAL: exit 11 do Python classificado como falha operacional" >&2
    exit 1
fi
if ! printf '%s' "$out" | grep -q 'VITE_REVERB_PORT/wssPort incorretos'; then
    echo "FATAL: mensagem funcional esperada ausente: $out" >&2
    exit 1
fi
echo "OK reverb rc=11 funcional"

echo "OK: test-staging-homolog-validate"