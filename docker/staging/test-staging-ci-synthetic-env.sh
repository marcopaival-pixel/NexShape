#!/usr/bin/env bash
# Regressão: provisionamento CI de docker/.env.staging (sem sobrescrever, limpeza garantida).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAKE_ROOT="${TMP}/fake-repo"
mkdir -p "${FAKE_ROOT}/docker"
cp "${ROOT}/docker/env.staging.example" "${FAKE_ROOT}/docker/env.staging.example"
export STAGING_REPO_ROOT="$FAKE_ROOT"
STAGING_CI_CREATED_CANONICAL_ENV=0

canonical="$(staging_ci_canonical_env_path)"
[ ! -f "$canonical" ] || { echo "FATAL: setup: canonical já existe" >&2; exit 1; }

staging_ci_provision_canonical_env_if_missing
[ -f "$canonical" ] || { echo "FATAL: provision não criou ficheiro" >&2; exit 1; }
[ "${STAGING_CI_CREATED_CANONICAL_ENV}" = "1" ] || { echo "FATAL: flag created" >&2; exit 1; }
grep -q '^APP_KEY=base64:' "$canonical" || { echo "FATAL: APP_KEY" >&2; exit 1; }
grep -q 'unit_test_db_secret' "$canonical" || { echo "FATAL: DB_PASSWORD sintética" >&2; exit 1; }

staging_ci_cleanup_provisioned_canonical_env
[ ! -f "$canonical" ] || { echo "FATAL: cleanup não removeu ficheiro criado" >&2; exit 1; }

echo "PREEXISTENT=1" >"$canonical"
staging_ci_provision_canonical_env_if_missing
grep -q '^PREEXISTENT=1' "$canonical" || { echo "FATAL: sobrescreveu .env.staging existente" >&2; exit 1; }
[ "${STAGING_CI_CREATED_CANONICAL_ENV}" = "0" ] || { echo "FATAL: flag created em preexistente" >&2; exit 1; }
staging_ci_cleanup_provisioned_canonical_env
grep -q '^PREEXISTENT=1' "$canonical" || { echo "FATAL: cleanup removeu ficheiro alheio" >&2; exit 1; }

rm -f "$canonical"
staging_ci_provision_canonical_env_if_missing
(
    set -euo pipefail
    export STAGING_REPO_ROOT="$FAKE_ROOT"
    STAGING_CI_CREATED_CANONICAL_ENV=1
    trap 'staging_ci_cleanup_provisioned_canonical_env' EXIT
    [ -f "$(staging_ci_canonical_env_path)" ]
    false
) || true
[ ! -f "$canonical" ] || { echo "FATAL: trap EXIT não limpou após falha simulada" >&2; exit 1; }

echo "OK: test-staging-ci-synthetic-env.sh"