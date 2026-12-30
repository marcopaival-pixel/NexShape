#!/usr/bin/env bash
# Regressão: tags fc9d812 na allowlist e validação estrutural com fixture derivada.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
VALIDATOR="${ROOT}/docker/staging/validate-compose-config.py"
FIXTURE_BASE="${ROOT}/docker/staging/fixtures/compose-effective-valid.json"

run_python3() {
    command -v python3 >/dev/null 2>&1 && python3 "$@" && return
    py -3 "$@"
}

for needle in \
    'nexshape-production-php:alpine-fc9d812' \
    'nexshape-production-web:fc9d812'; do
    grep -qF "$needle" "$VALIDATOR" || {
        echo "FATAL: allowlist sem $needle em validate-compose-config.py" >&2
        exit 1
    }
done

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

sed \
    -e 's/nexshape-production-php:alpine-79e1914/nexshape-production-php:alpine-fc9d812/g' \
    -e 's/nexshape-production-web:4b72297/nexshape-production-web:fc9d812/g' \
    "$FIXTURE_BASE" >"${TMP}/compose-effective-fc9d812.json"

run_python3 "$VALIDATOR" "${TMP}/compose-effective-fc9d812.json"

# Tags fora da allowlist continuam a reprovar.
if run_python3 "$VALIDATOR" "${ROOT}/docker/staging/fixtures/compose-effective-invalid-php-image.json" >/dev/null 2>&1; then
    echo "FATAL: esperava falha para imagem não autorizada" >&2
    exit 1
fi

echo "OK: allowlist fc9d812"