#!/usr/bin/env bash
# Falha o CI se referências antigas (PHP_DIGEST / PHP_BASE_DIGEST) reaparecerem fora de docs de migração.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

FILES=(
    docker/production/Dockerfile
    docker/compose.production.yaml
    .github/workflows/docker-production.yml
    docker/env.production.example
)

FAIL=0

for pattern in 'PHP_BASE_DIGEST' 'ARG PHP_DIGEST' 'PHP_DIGEST:'; do
    if grep -nE "$pattern" "${FILES[@]}" 2>/dev/null; then
        echo "FATAL: deprecated pattern '$pattern' in production sources" >&2
        FAIL=1
    fi
done

for required in PHP_CLI_DIGEST PHP_FPM_DIGEST PHP_CLI_BASE_DIGEST PHP_FPM_BASE_DIGEST; do
    if ! grep -q "$required" docker/production/Dockerfile docker/compose.production.yaml .github/workflows/docker-production.yml; then
        echo "FATAL: missing $required in production sources" >&2
        FAIL=1
    fi
done

if [ "$FAIL" -ne 0 ]; then
    exit 1
fi

echo "OK: PHP digest sources use CLI/FPM split"