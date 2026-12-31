#!/usr/bin/env bash
# Funções de isolamento staging 1 (sourced por staging-ops.sh e testes).
# Não executar diretamente.

STAGING_PROJECT_NAME="nexshape-staging-1"
STAGING_GUARD_VARS=(
    APP_KEY DB_DATABASE DB_HOST DB_USERNAME DB_PASSWORD MYSQL_ROOT_PASSWORD
    REDIS_PASSWORD REDIS_HOST NEXSHAPE_PHP_IMAGE NEXSHAPE_WEB_IMAGE
    NEXSHAPE_MYSQL_IMAGE NEXSHAPE_REDIS_IMAGE
    NEXSHAPE_STAGING_PROJECT
)
# Preenchido por staging_snapshot_external_shell_guard_vars (só variáveis já exportadas no shell de entrada).
_STAGING_EXTERNAL_GUARD_SNAPSHOT=()
_STAGING_GUARD_SNAPSHOT_DONE=""

# Regista variáveis de proteção presentes no ambiente antes de qualquer export interno dos scripts.
staging_snapshot_external_shell_guard_vars() {
    if [ -n "${_STAGING_GUARD_SNAPSHOT_DONE:-}" ]; then
        return 0
    fi
    local v
    _STAGING_EXTERNAL_GUARD_SNAPSHOT=()
    for v in "${STAGING_GUARD_VARS[@]}"; do
        if [ -n "${!v-}" ]; then
            _STAGING_EXTERNAL_GUARD_SNAPSHOT+=("$v")
        fi
    done
    _STAGING_GUARD_SNAPSHOT_DONE=1
}

staging_ensure_external_guard_snapshot() {
    if [ -z "${_STAGING_GUARD_SNAPSHOT_DONE:-}" ]; then
        staging_snapshot_external_shell_guard_vars
    fi
}

# Inicialização comum dos entrypoints administrativos (staging-ops, rollback, etc.).
# Chamar imediatamente após source deste ficheiro e antes de exportar variáveis da STAGING_GUARD_VARS.
staging_admin_entry_init() {
    STAGING_COMPOSE_PROJECT_NAME="${STAGING_COMPOSE_PROJECT_NAME:-${PROJECT_NAME:-nexshape-staging-1}}"
    PROJECT_NAME="$STAGING_COMPOSE_PROJECT_NAME"
    staging_snapshot_external_shell_guard_vars
    # Projeto Compose só via STAGING_COMPOSE_PROJECT_NAME / PROJECT_NAME — não reexportar NEXSHAPE_STAGING_PROJECT.
    unset NEXSHAPE_STAGING_PROJECT
}

# Interpreta saída da sonda users: -1 = tabela inexistente; 0+ = contagem; erro de consulta ≠ zero.
parse_users_table_count_output() {
    local rc="$1" out="${2//$'\r'/}"

    if [ "$rc" -ne 0 ]; then
        echo "FATAL: consulta MySQL users falhou (exit ${rc}): ${out:-<sem saída>}" >&2
        return 1
    fi
    out="$(printf '%s' "$out" | tr -d '[:space:]')"
    if [ -z "$out" ]; then
        echo "FATAL: consulta MySQL users retornou vazio (não assumir zero)" >&2
        return 1
    fi
    if ! [[ "$out" =~ ^-?[0-9]+$ ]]; then
        echo "FATAL: resposta MySQL users inválida (esperado inteiro): ${out}" >&2
        return 1
    fi
    if [ "$out" = "-1" ]; then
        echo "FATAL: tabela users inexistente em nexshape_staging após migrate" >&2
        return 1
    fi
    if [ "$out" -lt 0 ]; then
        echo "FATAL: contagem users negativa inesperada: ${out}" >&2
        return 1
    fi
    printf '%s' "$out"
}

env_var_from_file() {
    local key="$1"
    grep -E "^${key}=" "$ENV_FILE" 2>/dev/null | head -n1 | cut -d= -f2- | tr -d '\r' || true
}

resolve_canonical_env() {
    if [ ! -f "$ENV_FILE" ]; then
        echo "FATAL: missing $ENV_FILE — bash docker/staging/staging-ops.sh generate-env --write" >&2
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
    staging_ensure_external_guard_snapshot
    for v in "${_STAGING_EXTERNAL_GUARD_SNAPSHOT[@]}"; do
        echo "FATAL: variável $v exportada no shell — faça unset $v antes do staging." >&2
        return 1
    done
}

reject_project_name_override() {
    local compose_project="${STAGING_COMPOSE_PROJECT_NAME:-${PROJECT_NAME:-}}"
    if [ -n "${NEXSHAPE_STAGING_PROJECT:-}" ] && [ "${NEXSHAPE_STAGING_PROJECT}" != "$STAGING_PROJECT_NAME" ]; then
        echo "FATAL: NEXSHAPE_STAGING_PROJECT não pode alterar o projeto (use $STAGING_PROJECT_NAME)" >&2
        return 1
    fi
    if [ -n "$compose_project" ] && [ "$compose_project" != "$STAGING_PROJECT_NAME" ]; then
        echo "FATAL: projeto Compose deve ser $STAGING_PROJECT_NAME (got: ${compose_project})" >&2
        return 1
    fi
    if [ -n "${PROJECT_NAME:-}" ] && [ "${PROJECT_NAME}" != "$STAGING_PROJECT_NAME" ]; then
        echo "FATAL: projeto Compose deve ser $STAGING_PROJECT_NAME (got: ${PROJECT_NAME})" >&2
        return 1
    fi
}

reject_compose_config_mock_bypass() {
    if [ -n "${NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD:-}" ] && [ "${NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG:-}" != "1" ]; then
        echo "FATAL: NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD não permitido em operações reais." >&2
        return 1
    fi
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

app_key_raw_byte_count() {
    local b64="$1"
    if command -v python3 >/dev/null 2>&1; then
        python3 - "$b64" <<'PY'
import base64, sys
try:
    raw = base64.b64decode(sys.argv[1], validate=True)
except Exception:
    sys.exit(2)
print(len(raw))
PY
        return $?
    fi
    local raw
    raw="$(printf '%s' "$b64" | openssl base64 -d -A 2>/dev/null)" || return 2
    printf '%s' "$raw" | wc -c | tr -d ' \n'
}

validate_app_key() {
    local key b64 nbytes
    key="$(env_var_from_file APP_KEY)"
    if [ -z "$key" ] || [ "$key" = "base64:" ]; then
        echo "FATAL: defina APP_KEY exclusiva válida (base64:...) em $ENV_FILE" >&2
        return 1
    fi
    case "$key" in
        base64:*)
            b64="${key#base64:}"
            nbytes="$(app_key_raw_byte_count "$b64" 2>/dev/null)" || {
                echo "FATAL: APP_KEY base64: inválida (não decodifica)" >&2
                return 1
            }
            if [ "$nbytes" != "32" ]; then
                echo "FATAL: APP_KEY deve decodificar para exatamente 32 bytes (got: ${nbytes})" >&2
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

validate_trusted_proxies_staging() {
    if [ "${NEXSHAPE_STAGING_INGRESS:-}" != "1" ]; then
        return 0
    fi
    local tp script_dir
    tp="$(env_var_from_file TRUSTED_PROXIES)"
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if ! command -v python3 >/dev/null 2>&1; then
        echo "FATAL: python3 necessário para TRUSTED_PROXIES" >&2
        return 1
    fi
    python3 "${script_dir}/validate-trusted-proxies.py" "${tp:-}" --ingress-required
    # shellcheck source=docker/staging/staging-https-env-lib.sh
    # shellcheck disable=SC1091
    . "${script_dir}/staging-https-env-lib.sh"
    validate_staging_https_env_file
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
    local script_dir rc=0
    script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

    # Subshell + trap EXIT: evita RETURN trap vazando para o caller (set -u + json_tmp).
    (
        set -euo pipefail
        local json_tmp compose_cmd py_rc

        json_tmp="$(mktemp)" || exit 1
        chmod 600 "$json_tmp" || exit 1
        trap 'rm -f "$json_tmp"' EXIT

        reject_compose_config_mock_bypass || exit 1

        # shellcheck source=docker/staging/staging-compose-lib.sh
        . "$(dirname "${BASH_SOURCE[0]}")/staging-compose-lib.sh"
        STAGING_COMPOSE_PROJECT_NAME="${STAGING_PROJECT_NAME}"
        staging_compose_build_cmd || exit 1
        compose_cmd=("${STAGING_COMPOSE_CMD[@]}" config --format json)
        if [ -n "${NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD:-}" ]; then
            compose_cmd=(bash -c "$NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD")
        fi

        if ! "${compose_cmd[@]}" >"$json_tmp" 2>/dev/null; then
            echo "FATAL: docker compose config --format json falhou — verifique $ENV_FILE" >&2
            exit 1
        fi

        if ! command -v python3 >/dev/null 2>&1; then
            echo "FATAL: python3 necessário para validação estrutural do Compose" >&2
            exit 1
        fi

        set +e
        python3 "${script_dir}/validate-compose-config.py" "$json_tmp"
        py_rc=$?
        if [ "$py_rc" -eq 0 ]; then
            python3 "${script_dir}/validate-compose-resource-limits.py" "$json_tmp"
            py_rc=$?
        fi
        set -e
        exit "$py_rc"
    ) || rc=$?
    return "$rc"
}

require_staging_guards() {
    staging_ensure_external_guard_snapshot
    reject_project_name_override || return 1
    resolve_canonical_env || return 1
    reject_shell_env_overrides || return 1
    validate_app_key || return 1
    reject_placeholder_secrets || return 1
    validate_staging_database_name || return 1
    validate_no_prod_integrations || return 1
    validate_trusted_proxies_staging || return 1
    assert_compose_effective_config || return $?
}