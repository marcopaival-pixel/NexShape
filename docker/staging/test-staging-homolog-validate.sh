#!/usr/bin/env bash
# Regressão do validador pós-build homolog HTTPS (sem imagens reais; mock docker).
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

if [ ! -d "$FIXTURE" ]; then
    echo "FATAL: fixture ausente: $FIXTURE" >&2
    exit 1
fi

install_mock_docker() {
    local inspect_ok="${1:-1}"
    cat >"$TMP/docker" <<MOCK
#!/usr/bin/env bash
set -eu
FIXTURE_ROOT="\${NEXSHAPE_VALIDATE_FIXTURE:?}"
INSPECT_OK=${inspect_ok}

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

echo "==> mock docker: caminhos absolutos, entrypoint sh, Reverb"
install_mock_docker 0
export_path "$FIXTURE"
bash "$VALIDATE" \
    "nexshape-production-php:alpine-staging-https-1" \
    "nexshape-production-web:staging-https-1"
echo OK mock pass

echo "==> mock docker: host ausente nos assets"
BAD_FIX="${TMP}/bad-fixture"
cp -a "$FIXTURE" "$BAD_FIX"
printf '%s' 'window.Echo={key:"x",wsPort:443,forceTLS:!0};' >"${BAD_FIX}/web/public/build/assets/echo-homolog-fixture.js"
export_path "$BAD_FIX"
expect_fail "host homolog ausente" \
    bash "$VALIDATE" \
        "nexshape-production-php:alpine-staging-https-1" \
        "nexshape-production-web:staging-https-1"

echo "==> mock docker: imagem inexistente"
install_mock_docker 1
export_path "$FIXTURE"
expect_fail "docker image inspect" \
    bash "$VALIDATE" "missing:php" "missing:web"

echo "OK: test-staging-homolog-validate"