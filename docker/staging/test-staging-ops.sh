#!/usr/bin/env bash
# Testes locais dos mecanismos de proteção do staging 1.
#   bash docker/staging/test-staging-ops.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OPS="${ROOT}/docker/staging/staging-ops.sh"
GUARDS="${ROOT}/docker/staging/staging-guards.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> bash -n"
bash -n "$OPS"
bash -n "$GUARDS"
echo OK syntax

write_valid_env() {
    local dest="$1"
    cp "${ROOT}/docker/env.staging.example" "$dest"
    sed -i.bak \
        -e 's|^APP_KEY=.*|APP_KEY=base64:dGVzdGtleXRlc3RrZXl0ZXN0a2V5dGVzdGs=|' \
        -e 's|^DB_PASSWORD=.*|DB_PASSWORD=unit_test_db_secret_32chars_xx|' \
        -e 's|^MYSQL_ROOT_PASSWORD=.*|MYSQL_ROOT_PASSWORD=unit_test_root_secret_32c_xx|' \
        -e 's|^REDIS_PASSWORD=.*|REDIS_PASSWORD=unit_test_redis_secret_32c_xx|' \
        -e 's|^BACKUP_ARCHIVE_PASSWORD=.*|BACKUP_ARCHIVE_PASSWORD=unit_test_backup_secret_32_xx|' \
        -e 's|^REVERB_APP_SECRET=.*|REVERB_APP_SECRET=unit_test_reverb_secret_value|' \
        "$dest"
    rm -f "${dest}.bak"
    chmod 600 "$dest" 2>/dev/null || true
}

MOCK_CONFIG='name: nexshape-staging-1
volumes:
  nexshape-staging-1-mysql:
    name: nexshape-staging-1-mysql'

run_guards() {
    ENV_FILE="$1" CANONICAL_ENV="$1" COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="printf '%s\n' \"$MOCK_CONFIG\"" \
        bash -c "source '$GUARDS'; require_staging_guards"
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
    echo "OK fail-fast: $label"
}

ENV_OK="${TMP}/.env.staging"
write_valid_env "$ENV_OK"

echo "==> guards válidos"
run_guards "$ENV_OK"
echo OK guards válidos

ENV_BAD_DB="${TMP}/bad-db.env"
write_valid_env "$ENV_BAD_DB"
sed -i.bak 's|^DB_DATABASE=.*|DB_DATABASE=projetoacademia|' "$ENV_BAD_DB"
rm -f "${ENV_BAD_DB}.bak"
expect_fail "DB_DATABASE produção" run_guards "$ENV_BAD_DB"

ENV_CHANGE="${TMP}/change.env"
write_valid_env "$ENV_CHANGE"
sed -i.bak 's|^DB_PASSWORD=.*|DB_PASSWORD=CHANGE_ME_staging_db|' "$ENV_CHANGE"
rm -f "${ENV_CHANGE}.bak"
expect_fail "CHANGE_ME" run_guards "$ENV_CHANGE"

ENV_CANON="${TMP}/canonical.env"
write_valid_env "$ENV_CANON"
expect_fail "NEXSHAPE_STAGING_ENV_FILE não canónico" \
    env ENV_FILE="$ENV_CANON" CANONICAL_ENV="${ROOT}/docker/.env.staging" COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="printf '%s\n' '$MOCK_CONFIG'" \
        bash -c "source '$GUARDS'; ENV_FILE='$ENV_CANON'; CANONICAL_ENV='${ROOT}/docker/.env.staging'; require_staging_guards"

echo "==> generate-env (stdout)"
out="$(bash "$OPS" generate-env)"
echo "$out" | grep -q '^APP_KEY=base64:' || { echo "FATAL: sem APP_KEY" >&2; exit 1; }
echo OK generate-env

echo "==> tags VPS em env.staging.example"
grep -q 'nexshape-production-web:7218ea4' "${ROOT}/docker/env.staging.example"
grep -q 'nexshape-production-mysql:c197221' "${ROOT}/docker/env.staging.example"
grep -q 'nexshape-production-redis:c197221' "${ROOT}/docker/env.staging.example"
grep -q 'NEXSHAPE_PULL_POLICY=never' "${ROOT}/docker/env.staging.example"
echo OK tags

echo "OK: test-staging-ops.sh"