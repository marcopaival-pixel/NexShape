#!/usr/bin/env bash
# Valida merge Compose staging: base + internal + resource-limits [+ ingress opcional].
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"

run_python3() {
    command -v python3 >/dev/null 2>&1 && python3 "$@" && return
    py -3 "$@"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

write_env() {
    cp "${ROOT}/docker/env.staging.example" "$TMP/.env.staging"
    sed -i.bak \
        -e 's|^APP_KEY=.*|APP_KEY=base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=|' \
        -e 's|^DB_PASSWORD=.*|DB_PASSWORD=unit_test_db_secret_32chars_xx|' \
        -e 's|^MYSQL_ROOT_PASSWORD=.*|MYSQL_ROOT_PASSWORD=unit_test_root_secret_32c_xx|' \
        -e 's|^REDIS_PASSWORD=.*|REDIS_PASSWORD=unit_test_redis_secret_32c_xx|' \
        -e 's|^NEXSHAPE_PHP_IMAGE=.*|NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-0bfc4c0|' \
        -e 's|^NEXSHAPE_WEB_IMAGE=.*|NEXSHAPE_WEB_IMAGE=nexshape-production-web:0bfc4c0|' \
        -e 's|^NEXSHAPE_MYSQL_IMAGE=.*|NEXSHAPE_MYSQL_IMAGE=nexshape-production-mysql:c197221|' \
        -e 's|^NEXSHAPE_REDIS_IMAGE=.*|NEXSHAPE_REDIS_IMAGE=nexshape-production-redis:c197221|' \
        "$TMP/.env.staging"
    rm -f "$TMP/.env.staging.bak"
    grep -q '^NEXSHAPE_PHP_IMAGE=' "$TMP/.env.staging" || echo 'NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-0bfc4c0' >>"$TMP/.env.staging"
    grep -q '^NEXSHAPE_WEB_IMAGE=' "$TMP/.env.staging" || echo 'NEXSHAPE_WEB_IMAGE=nexshape-production-web:0bfc4c0' >>"$TMP/.env.staging"
    grep -q '^NEXSHAPE_MYSQL_IMAGE=' "$TMP/.env.staging" || echo 'NEXSHAPE_MYSQL_IMAGE=nexshape-production-mysql:c197221' >>"$TMP/.env.staging"
    grep -q '^NEXSHAPE_REDIS_IMAGE=' "$TMP/.env.staging" || echo 'NEXSHAPE_REDIS_IMAGE=nexshape-production-redis:c197221' >>"$TMP/.env.staging"
}

if ! command -v docker >/dev/null 2>&1; then
    echo "SKIP: docker não disponível"
    exit 0
fi

write_env
export ENV_FILE="$TMP/.env.staging"
export NEXSHAPE_STAGING_PROJECT=nexshape-staging-1

merge_and_validate() {
    local mode="$1"
    export NEXSHAPE_STAGING_INGRESS="${2:-0}"
    staging_compose_build_cmd
    local json="${TMP}/compose-${mode}.json"
    "${STAGING_COMPOSE_CMD[@]}" config --format json >"$json"
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$json"
    run_python3 "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$json"
    echo "OK merge ${mode}"
}

merge_and_validate "ssh-tunnel" 0
merge_and_validate "ingress-https" 1

echo "OK: test-staging-compose-merge.sh"