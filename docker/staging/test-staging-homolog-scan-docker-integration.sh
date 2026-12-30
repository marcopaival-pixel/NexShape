#!/usr/bin/env bash
# Integração Docker real: runtime PHP-FPM + scan (scanners mockados — exit 0).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SCAN="${ROOT}/docker/staging/scan-staging-homolog-images.sh"
PHP_TAG="${NEXSHAPE_HOMOLOG_SCAN_PHP_TAG:-nexshape-homolog-scan-php:ci}"
WEB_TAG="${NEXSHAPE_HOMOLOG_SCAN_WEB_TAG:-nexshape-homolog-scan-web:ci}"

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: docker ausente (integração scan homolog)" >&2
    exit 0
fi

if ! docker info >/dev/null 2>&1; then
    echo "SKIP: docker daemon indisponível" >&2
    exit 0
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "SKIP: python3 necessário para política Grype" >&2
    exit 0
fi

HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"
VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY:-ci_homolog_reverb_public_key}"
VITE_REVERB_HOST="${VITE_REVERB_HOST:-$HOMOLOG_HOST}"
VITE_REVERB_PORT="${VITE_REVERB_PORT:-443}"
VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME:-https}"

COMMON_VITE=(
    --build-arg "VITE_BROADCAST_CONNECTION=reverb"
    --build-arg "VITE_REVERB_APP_KEY=${VITE_REVERB_APP_KEY}"
    --build-arg "VITE_REVERB_HOST=${VITE_REVERB_HOST}"
    --build-arg "VITE_REVERB_PORT=${VITE_REVERB_PORT}"
    --build-arg "VITE_REVERB_SCHEME=${VITE_REVERB_SCHEME}"
)

if ! docker image inspect "$PHP_TAG" >/dev/null 2>&1; then
    echo "==> build PHP Alpine (Dockerfile.php-alpine, target php-runtime)"
    docker build -f "${ROOT}/docker/production/Dockerfile.php-alpine" \
        --target php-runtime \
        --build-arg "NEXSHAPE_BUILD_VERSION=homolog-scan-ci" \
        "${COMMON_VITE[@]}" \
        -t "${PHP_TAG}" \
        "${ROOT}"
fi

if ! docker image inspect "$WEB_TAG" >/dev/null 2>&1; then
    echo "==> build Web Nginx Alpine (Dockerfile, target nginx-runtime)"
    docker build -f "${ROOT}/docker/production/Dockerfile" \
        --target nginx-runtime \
        --build-arg "NEXSHAPE_BUILD_VERSION=homolog-scan-ci" \
        "${COMMON_VITE[@]}" \
        -t "${WEB_TAG}" \
        "${ROOT}"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
MOCK_BIN="$TMP/bin"
mkdir -p "$MOCK_BIN"

cat >"$MOCK_BIN/syft" <<'MOCKSYFT'
#!/usr/bin/env bash
printf '%s\n' '{"bomFormat":"CycloneDX","specVersion":"1.5","components":[{"name":"pkg"}]}'
MOCKSYFT
cat >"$MOCK_BIN/grype" <<'MOCKGRYPE'
#!/usr/bin/env bash
cat <<'JSON'
{"matches":[],"source":{"type":"sbom"}}
JSON
MOCKGRYPE
cat >"$MOCK_BIN/trivy" <<'MOCKTRIVY'
#!/usr/bin/env bash
set -euo pipefail
body='{"Results":[]}'
format=""
output=""
exit_code=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        image) shift ;;
        --format) shift; format="${1:-}"; shift ;;
        --output) shift; output="${1:-}"; shift ;;
        --severity) shift; shift ;;
        --exit-code) shift; exit_code="${1:-}"; shift ;;
        --download-db-only|--skip-db-update) shift ;;
        -*) shift ;;
        *) shift ;;
    esac
done
if [ -n "$exit_code" ]; then
    exit 0
fi
if [ "$format" = table ]; then
    [ -n "$output" ] && printf 'TABLE\n' >"$output" || printf 'TABLE\n'
    exit 0
fi
if [ -n "$output" ]; then
    printf '%s\n' "$body" >"$output"
else
    printf '%s\n' "$body"
fi
exit 0
MOCKTRIVY
chmod +x "$MOCK_BIN"/*

REPORT="$TMP/staging-scan-evidence"
export PATH="$MOCK_BIN:$PATH"
export NEXSHAPE_STAGING_EVIDENCE="$REPORT"
export NEXSHAPE_TRIVY_SKIP_DB_UPDATE=1
export NEXSHAPE_SCANNER_BACKEND=host

echo "==> scan homolog integrado (runtime real + scanners mock)"
set +e
out="$(bash "$SCAN" "$PHP_TAG" "$WEB_TAG" 2>&1)"
rc=$?
set -e

printf '%s\n' "$out"

if [ "$rc" -ne 0 ]; then
    echo "FATAL: esperava exit=0 com runtime real; obtido=$rc" >&2
    exit 1
fi

if ! printf '%s\n' "$out" | grep -q '\[OK\] nexshape-validate-php-fpm-runtime'; then
    echo "FATAL: log OK do validador php-fpm-runtime ausente" >&2
    exit 1
fi
if ! printf '%s\n' "$out" | grep -q '\[INÍCIO\] Grype/Trivy/SBOM'; then
    echo "FATAL: etapa de scan não alcançada" >&2
    exit 1
fi
if ! printf '%s\n' "$out" | grep -q '\[OK\] scan vulnerabilidades'; then
    echo "FATAL: scan não concluiu com sucesso" >&2
    exit 1
fi
if [ ! -f "$REPORT/summary.txt" ]; then
    echo "FATAL: summary.txt ausente em $REPORT" >&2
    exit 1
fi

echo "OK: test-staging-homolog-scan-docker-integration"