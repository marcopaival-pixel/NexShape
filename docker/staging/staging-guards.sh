#!/usr/bin/env bash
# Funções de isolamento staging 1 (sourced por staging-ops.sh e testes).
# Não executar diretamente.

STAGING_GUARD_VARS=(
    APP_KEY DB_DATABASE DB_HOST DB_USERNAME DB_PASSWORD MYSQL_ROOT_PASSWORD
    REDIS_PASSWORD REDIS_HOST NEXSHAPE_PHP_IMAGE NEXSHAPE_WEB_IMAGE
    NEXSHAPE_MYSQL_IMAGE NEXSHAPE_REDIS_IMAGE
)

env_var_from_file() {
    local key="$1"
    grep -E "^${key}=" "$ENV_FILE" 2>/dev/null | head -n1 | cut -d= -f2- | tr -d '\r' || true
}

resolve_canonical_env() {
    if [ ! -f "$ENV_FILE" ]; then
        echo "FATAL: missing $ENV_FILE — cp docker/env.staging.example docker/.env.staging" >&2
        return 1
    fi
    local resolved expected
    resolved="$(cd "$(dirname "$ENV_FILE")" && pwd)/$(basename "$ENV_FILE")"
    expected="$(cd "$(dirname "$CANONICAL_ENV")" && pwd)/$(basename "$CANONICAL_ENV")"
    if [ "$resolved" != "$expected" ]; then
        echo "FATAL: NEXSHAPE_STAGING_ENV_FILE deve ser $CANONICAL_ENV (got $ENV_FILE)" >&2
        return 1
    fi
    if [ "$(uname -s 2>/dev/null || echo Unknown)" != "MINGW"* ] && [ "$(uname -s 2>/dev/null || echo Unknown)" != "MSYS"* ]; then
        local mode
        mode="$(stat -c '%a' "$ENV_FILE" 2>/dev/null || stat -f '%OLp' "$ENV_FILE" 2>/dev/null || echo "")"
        if [ -n "$mode" ] && [ "$mode" != "600" ]; then
            echo "FATAL: permissões de $ENV_FILE devem ser 600 (atual: $mode). chmod 600 $ENV_FILE" >&2
            return 1
        fi
    fi
}

reject_shell_env_overrides() {
    local v
    for v in "${STAGING_GUARD_VARS[@]}"; do
        if [ -n "${!v-}" ]; then
            echo "FATAL: variável $v exportada no shell — faça unset $v antes do staging." >&2
            return 1
        fi
    done
}

reject_placeholder_secrets() {
    local val
    for val in \
        "$(env_var_from_file DB_PASSWORD)" \
        "$(env_var_from_file MYSQL_ROOT_PASSWORD)" \
        "$(env_var_from_file REDIS_PASSWORD)" \
        "$(env_var_from_file BACKUP_ARCHIVE_PASSWORD)" \
        "$(env_var_from_file REVERB_APP_SECRET)"; do
        if [ -z "$val" ] || echo "$val" | grep -qi 'CHANGE_ME'; then
            echo "FATAL: credenciais CHANGE_ME ou vazias em $ENV_FILE — use generate-env ou edite manualmente." >&2
            return 1
        fi
    done
}

validate_app_key() {
    local key
    key="$(env_var_from_file APP_KEY)"
    if [ -z "$key" ] || [ "$key" = "base64:" ]; then
        echo "FATAL: defina APP_KEY exclusiva válida (base64:...) em $ENV_FILE" >&2
        return 1
    fi
    case "$key" in
        base64:*)
            if [ "${#key}" -lt 20 ]; then
                echo "FATAL: APP_KEY base64: inválida (curta demais)" >&2
                return 1
            fi
            ;;
        *)
            echo "FATAL: APP_KEY deve começar com base64: (Laravel)" >&2
            return 1
            ;;
    esac
}

validate_staging_database_name() {
    local db
    db="$(env_var_from_file DB_DATABASE)"
    if [ "$db" != "nexshape_staging" ]; then
        echo "FATAL: DB_DATABASE deve ser exatamente nexshape_staging (got: ${db:-<vazio>})" >&2
        return 1
    fi
}

validate_no_prod_integrations() {
    local fh sso
    fh="$(env_var_from_file FINANCE_HUB_READ_TOKEN)"
    sso="$(env_var_from_file PORTAL_CENTRAL_SSO_ENABLED)"
    if [ "${sso,,}" = "true" ]; then
        echo "FATAL: PORTAL_CENTRAL_SSO_ENABLED=true não permitido na homologação inicial." >&2
        return 1
    fi
    if [ -n "$fh" ]; then
        echo "FATAL: FINANCE_HUB_READ_TOKEN deve ficar vazio no staging 1 inicial." >&2
        return 1
    fi
}

assert_compose_effective_config() {
  # Se NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD estiver definido (testes), usa-o em vez de docker compose.
  local compose_cmd=(docker compose -p "$PROJECT_NAME" -f "$COMPOSE_FILE" --env-file "$ENV_FILE" config)
  if [ -n "${NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD:-}" ]; then
    compose_cmd=(bash -c "$NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD")
  fi
    local rendered
    rendered="$("${compose_cmd[@]}" 2>/dev/null)" || {
        echo "FATAL: docker compose config falhou — verifique $ENV_FILE" >&2
        return 1
    }
    echo "$rendered" | grep -q 'name: nexshape-staging-1' || {
        echo "FATAL: projeto Compose não é nexshape-staging-1" >&2
        return 1
    }
    if echo "$rendered" | grep -qi 'nexshape-production'; then
        echo "FATAL: config referencia recursos de produção" >&2
        return 1
    fi
    if echo "$rendered" | grep -qE 'DB_DATABASE:.*projetoacademia'; then
        echo "FATAL: DB_DATABASE de produção detectado no compose renderizado" >&2
        return 1
    fi
    echo "$rendered" | grep -q 'nexshape-staging-1-mysql' || {
        echo "FATAL: volume MySQL staging não encontrado na config efetiva" >&2
        return 1
    }
}

require_staging_guards() {
    resolve_canonical_env || return 1
    reject_shell_env_overrides || return 1
    validate_app_key || return 1
    reject_placeholder_secrets || return 1
    validate_staging_database_name || return 1
    validate_no_prod_integrations || return 1
    assert_compose_effective_config || return 1
}