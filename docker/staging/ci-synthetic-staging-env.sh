#!/usr/bin/env bash
# Credenciais e docker/.env.staging sintéticos para CI (checkout sem secrets versionados).
# Nunca sobrescreve docker/.env.staging preexistente; remove só o que este script criar.
set -euo pipefail

_staging_ci_env_lib_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAGING_REPO_ROOT="${STAGING_REPO_ROOT:-$(cd "${_staging_ci_env_lib_dir}/../.." && pwd)}"
STAGING_CI_CREATED_CANONICAL_ENV="${STAGING_CI_CREATED_CANONICAL_ENV:-0}"

staging_ci_canonical_env_path() {
    echo "${STAGING_REPO_ROOT}/docker/.env.staging"
}

# Falha no CI quando um teste obrigatório tentaria SKIP (imagens reais exigidas).
staging_ci_forbid_skip() {
    local reason="$1"
    if [ "${NEXSHAPE_CI_REQUIRE_REAL_IMAGES:-}" = "1" ]; then
        echo "FATAL: teste obrigatório não pode ser ignorado: $reason" >&2
        exit 1
    fi
}

# Escreve env de teste a partir de docker/env.staging.example (sem openssl — determinístico no CI).
staging_ci_write_synthetic_env_to() {
    local dest="$1"
    local example="${STAGING_REPO_ROOT}/docker/env.staging.example"
    if [ ! -f "$example" ]; then
        echo "FATAL: modelo ausente: $example" >&2
        return 1
    fi
    local php_image="${NEXSHAPE_CI_PHP_IMAGE:-nexshape-production-php:alpine-fc9d812}"
    local web_image="${NEXSHAPE_CI_WEB_IMAGE:-nexshape-production-web:fc9d812}"
    local mysql_image="${NEXSHAPE_CI_MYSQL_IMAGE:-nexshape-production-mysql:c197221}"
    local redis_image="${NEXSHAPE_CI_REDIS_IMAGE:-nexshape-production-redis:c197221}"

    cp "$example" "$dest"
    sed -i.bak \
        -e 's|^APP_KEY=.*|APP_KEY=base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=|' \
        -e 's|^DB_PASSWORD=.*|DB_PASSWORD=unit_test_db_secret_32chars_xx|' \
        -e 's|^MYSQL_ROOT_PASSWORD=.*|MYSQL_ROOT_PASSWORD=unit_test_root_secret_32c_xx|' \
        -e 's|^REDIS_PASSWORD=.*|REDIS_PASSWORD=unit_test_redis_secret_32c_xx|' \
        -e 's|^BACKUP_ARCHIVE_PASSWORD=.*|BACKUP_ARCHIVE_PASSWORD=unit_test_backup_secret_32_xx|' \
        -e 's|^REVERB_APP_SECRET=.*|REVERB_APP_SECRET=unit_test_reverb_secret_value|' \
        -e "s|^NEXSHAPE_PHP_IMAGE=.*|NEXSHAPE_PHP_IMAGE=${php_image}|" \
        -e "s|^NEXSHAPE_WEB_IMAGE=.*|NEXSHAPE_WEB_IMAGE=${web_image}|" \
        -e "s|^NEXSHAPE_MYSQL_IMAGE=.*|NEXSHAPE_MYSQL_IMAGE=${mysql_image}|" \
        -e "s|^NEXSHAPE_REDIS_IMAGE=.*|NEXSHAPE_REDIS_IMAGE=${redis_image}|" \
        "$dest"
    rm -f "${dest}.bak"
    grep -q '^NEXSHAPE_PHP_IMAGE=' "$dest" || echo "NEXSHAPE_PHP_IMAGE=${php_image}" >>"$dest"
    grep -q '^NEXSHAPE_WEB_IMAGE=' "$dest" || echo "NEXSHAPE_WEB_IMAGE=${web_image}" >>"$dest"
    grep -q '^NEXSHAPE_MYSQL_IMAGE=' "$dest" || echo "NEXSHAPE_MYSQL_IMAGE=${mysql_image}" >>"$dest"
    grep -q '^NEXSHAPE_REDIS_IMAGE=' "$dest" || echo "NEXSHAPE_REDIS_IMAGE=${redis_image}" >>"$dest"
    chmod 600 "$dest" 2>/dev/null || true
}

# Cria docker/.env.staging só se ausente (env_file dos serviços exige path canónico).
staging_ci_provision_canonical_env_if_missing() {
    local canonical
    canonical="$(staging_ci_canonical_env_path)"
    if [ -f "$canonical" ]; then
        STAGING_CI_CREATED_CANONICAL_ENV=0
        return 0
    fi
    umask 077
    staging_ci_write_synthetic_env_to "$canonical"
    STAGING_CI_CREATED_CANONICAL_ENV=1
}

staging_ci_cleanup_provisioned_canonical_env() {
    if [ "${STAGING_CI_CREATED_CANONICAL_ENV:-0}" != "1" ]; then
        return 0
    fi
    local canonical
    canonical="$(staging_ci_canonical_env_path)"
    rm -f "$canonical"
    STAGING_CI_CREATED_CANONICAL_ENV=0
}

staging_ci_require_image_local() {
    local ref="$1"
    if ! docker image inspect "$ref" >/dev/null 2>&1; then
        staging_ci_forbid_skip "imagem ausente no runner: ${ref}"
        echo "SKIP: imagem ausente: ${ref}"
        return 1
    fi
    return 0
}