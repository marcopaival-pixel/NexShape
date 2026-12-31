#!/usr/bin/env bash
# Operações staging 1 — homologação C1–C15 (VPS). Não toca produção.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
CANONICAL_ENV="${REPO_ROOT}/docker/.env.staging"
ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-$CANONICAL_ENV}"
# Lê projeto externo só para deteção em guards — não exportar NEXSHAPE_STAGING_PROJECT antes dos guards.
STAGING_COMPOSE_PROJECT_NAME="${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}"
PROJECT_NAME="$STAGING_COMPOSE_PROJECT_NAME"
EVIDENCE_DIR="${NEXSHAPE_STAGING_EVIDENCE:-/root/nexshape-security/staging-homolog-$(date +%Y%m%d)}"

# shellcheck source=docker/staging/staging-compose-lib.sh
. "$(dirname "$0")/staging-compose-lib.sh"
export STAGING_REPO_ROOT="$REPO_ROOT"

# shellcheck source=docker/staging/staging-guards.sh
. "$(dirname "$0")/staging-guards.sh"
staging_admin_entry_init

COMPOSE_FILE="$STAGING_COMPOSE_FILE"
COMPOSE_NETWORK_ISOLATION="$STAGING_COMPOSE_NETWORK_INTERNAL"
COMPOSE_RESOURCE_LIMITS="$STAGING_COMPOSE_RESOURCE_LIMITS"
COMPOSE_INGRESS_OVERRIDE="$STAGING_COMPOSE_INGRESS"

staging_admin_build_compose_cmd
COMPOSE=("${STAGING_COMPOSE_CMD[@]}")

usage() {
    cat <<'EOF'
Uso: docker/staging/staging-ops.sh <comando>

Comandos:
  init              MySQL/Redis, migrate único, seed controlado, depois stack completa
  validate          Smoke tests infra + Laravel (PASS/FAIL, exit code real)
  validate-config   Só checagens de isolamento/credenciais (sem subir serviços)
  generate-env      Gera credenciais exclusivas (stdout); --write cria docker/.env.staging a partir do example
  rollback          Para containers; volumes só com confirmação explícita
  status            docker compose ps + health
  logs              tail php/web (opcional: serviço como 2º arg)
  ingress-preflight Traefik/rede/proxy (staging-ingress.sh preflight)
  ingress-pre-install  preflight + guards HTTPS (NEXSHAPE_STAGING_INGRESS=1)

Variáveis:
  NEXSHAPE_STAGING_ENV_FILE     default: docker/.env.staging (caminho canónico obrigatório)
  NEXSHAPE_STAGING_EVIDENCE     default: /root/nexshape-security/staging-homolog-YYYYMMDD
  (projeto Compose fixo: nexshape-staging-1 — NEXSHAPE_STAGING_PROJECT no shell é rejeitado)
  NEXSHAPE_STAGING_DESTROY_VOLUMES=1  obrigatório para rollback destruir volumes
  NEXSHAPE_STAGING_INGRESS=1         inclui docker/compose.staging.ingress.yaml (Traefik)
  Sempre aplicados: compose.staging.yaml + network-internal.yaml + resource-limits.yaml
EOF
}

require_staging_guards_or_exit() {
    require_staging_guards || exit 1
}

mysql_app_probe() {
    local user pass db
    user="$(env_var_from_file DB_USERNAME)"
    pass="$(env_var_from_file DB_PASSWORD)"
    db="$(env_var_from_file DB_DATABASE)"
    "${COMPOSE[@]}" exec -T mysql mysql -h 127.0.0.1 -u"$user" -p"$pass" -Nse "SELECT 1" "$db" >/dev/null
}

users_table_count() {
    local user pass db out rc
    user="$(env_var_from_file DB_USERNAME)"
    pass="$(env_var_from_file DB_PASSWORD)"
    db="$(env_var_from_file DB_DATABASE)"
    set +e
    out="$("${COMPOSE[@]}" exec -T mysql mysql -h 127.0.0.1 -u"$user" -p"$pass" -Nse \
        "SELECT IF(
            EXISTS(
                SELECT 1 FROM information_schema.tables
                WHERE table_schema = '${db}' AND table_name = 'users'
            ),
            (SELECT COUNT(*) FROM \`${db}\`.users),
            -1
        )" "$db" 2>&1)"
    rc=$?
    set -e
    parse_users_table_count_output "$rc" "$out"
}

cmd_init() {
    require_staging_guards_or_exit
    cd "$REPO_ROOT"

    echo "==> Subindo MySQL e Redis..."
    "${COMPOSE[@]}" up -d --wait mysql redis

    echo "==> Validando banco nexshape_staging (utilizador da aplicação)..."
    mysql_app_probe

    echo "==> Migrations (única etapa, RUN_MIGRATIONS=false nos containers)..."
    "${COMPOSE[@]}" run --rm --no-deps \
        -e RUN_MIGRATIONS=false \
        -e OPTIMIZE_ON_START=false \
        php php artisan migrate --force --no-interaction

    local users
    users="$(users_table_count)" || exit 1
    if [ "$users" = "0" ]; then
        echo "==> Seed sintético (DatabaseSeeder — dados modelo, sem integrações externas)..."
        "${COMPOSE[@]}" run --rm --no-deps \
            -e RUN_MIGRATIONS=false \
            -e OPTIMIZE_ON_START=false \
            php php artisan db:seed --class=DatabaseSeeder --force --no-interaction
    else
        echo "SKIP seed: tabela users já tem ${users} registro(s) (reexecução segura)."
    fi

    echo "==> Subindo PHP, Nginx, fila, scheduler e Reverb..."
    "${COMPOSE[@]}" up -d --wait

    echo "==> Caches Laravel..."
    "${COMPOSE[@]}" exec -T php php artisan config:cache --no-interaction

    local http_port
    http_port="$(env_var_from_file STAGING_HTTP_PORT)"
    http_port="${http_port:-18081}"
    local reverb_port
    reverb_port="$(env_var_from_file STAGING_REVERB_PORT)"
    reverb_port="${reverb_port:-18082}"
    echo "OK: staging 1 iniciado. HTTP via túnel: 127.0.0.1:${http_port} | Reverb WS: 127.0.0.1:${reverb_port}"
}

cmd_validate_config() {
    require_staging_guards_or_exit
    echo "PASS: validate-config (isolamento, credenciais, compose efetivo)"
}

cmd_validate() {
    require_staging_guards_or_exit
    mkdir -p "$EVIDENCE_DIR"
    cd "$REPO_ROOT"

    local failures=0
    local report="$EVIDENCE_DIR/infra-smoke.txt"
    : >"$report"

    log_section() { echo "" | tee -a "$report"; echo "=== $1 ===" | tee -a "$report"; }
    pass() { echo "PASS: $1" | tee -a "$report"; }
    fail() { echo "FAIL: $1" | tee -a "$report"; failures=$((failures + 1)); }

    log_section "staging validate $(date -Iseconds 2>/dev/null || date)"
    "${COMPOSE[@]}" ps | tee -a "$report"

    log_section "Laravel about"
    if "${COMPOSE[@]}" exec -T php php artisan about >>"$report" 2>&1; then
        pass "artisan about"
    else
        fail "artisan about"
    fi

    log_section "HTTP /up (nginx → php-fpm)"
    if "${COMPOSE[@]}" exec -T web wget -qO- http://127.0.0.1/up >>"$report" 2>&1; then
        pass "GET /up"
    else
        fail "GET /up"
    fi

    log_section "MySQL (utilizador aplicação)"
    if mysql_app_probe >>"$report" 2>&1; then
        pass "mysql app user SELECT 1"
    else
        fail "mysql app user SELECT 1"
    fi

    log_section "Redis AUTH"
    if "${COMPOSE[@]}" exec -T redis redis-cli -a "$(env_var_from_file REDIS_PASSWORD)" ping 2>/dev/null | grep -q PONG; then
        pass "redis ping"
        echo "PONG" >>"$report"
    else
        fail "redis ping"
    fi

    log_section "OPcache (php-fpm SAPI, não CLI)"
    local oc_fpm
    oc_fpm="$("${COMPOSE[@]}" exec -T php sh -c 'php-fpm -i 2>/dev/null' | grep -E '^opcache\.enable ' | awk '{print $3}' || true)"
    echo "opcache.enable (php-fpm -i)=$oc_fpm" >>"$report"
    case "${oc_fpm,,}" in
        1|on|yes|true)
            pass "opcache FPM enabled"
            ;;
        *)
            fail "opcache FPM enabled (got: ${oc_fpm:-<empty>})"
            ;;
    esac

    log_section "php-fpm -t"
    if "${COMPOSE[@]}" exec -T php php-fpm -t >>"$report" 2>&1; then
        pass "php-fpm -t"
    else
        fail "php-fpm -t"
    fi

    log_section "PHP-FPM runtime (master ativo, logs ficheiro, :9000)"
    if "${COMPOSE[@]}" exec -T php sh -c 'test -w storage/logs/php-fpm-error.log && test -w storage/logs/php-fpm-access.log && for p in /proc/[0-9]*/comm; do grep -q php-fpm "$p" 2>/dev/null && exit 0; done; exit 1' >>"$report" 2>&1 \
        && "${COMPOSE[@]}" exec -T php php -r 'exit(@fsockopen("127.0.0.1",9000)?0:1);' >>"$report" 2>&1; then
        pass "php-fpm runtime (processo, logs, TCP 9000)"
    else
        fail "php-fpm runtime (processo ou logs storage/logs/php-fpm-*.log ou :9000)"
    fi

    log_section "Resumo"
    if [ "$failures" -eq 0 ]; then
        pass "all checks (${failures} failures)"
        echo "Evidências em $EVIDENCE_DIR"
        exit 0
    fi
    fail "total failures: $failures"
    echo "Evidências em $EVIDENCE_DIR"
    exit "$failures"
}

cmd_rollback() {
    require_staging_guards_or_exit
    cd "$REPO_ROOT"

    if [ "${NEXSHAPE_STAGING_DESTROY_VOLUMES:-}" = "1" ]; then
        echo "Confirmação: remover volumes nexshape-staging-1-* (dados de teste)?"
        read -r -p "Digite o nome do projeto Compose para confirmar [${PROJECT_NAME}]: " confirm
        if [ "$confirm" != "$PROJECT_NAME" ]; then
            echo "Abortado: confirmação não coincide com ${PROJECT_NAME}" >&2
            exit 1
        fi
        "${COMPOSE[@]}" down -v
        echo "OK: containers parados; volumes staging removidos."
    else
        "${COMPOSE[@]}" down
        echo "OK: containers parados (volumes preservados). Para apagar volumes: NEXSHAPE_STAGING_DESTROY_VOLUMES=1 + confirmação interativa."
    fi
}

cmd_generate_env() {
    local write=0
    if [ "${1:-}" = "--write" ]; then
        write=1
    fi
    if ! command -v openssl >/dev/null 2>&1; then
        echo "FATAL: openssl necessário para generate-env" >&2
        exit 1
    fi
    local app_key db_pass root_pass redis_pass backup_pass reverb_secret
    app_key="base64:$(openssl rand -base64 32)"
    db_pass="$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
    root_pass="$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
    redis_pass="$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
    backup_pass="$(openssl rand -base64 24 | tr -d '/+=' | head -c 32)"
    reverb_secret="$(openssl rand -hex 24)"

    if [ "$write" -eq 1 ]; then
        if [ -f "$CANONICAL_ENV" ]; then
            echo "FATAL: $CANONICAL_ENV já existe — remova ou edite manualmente" >&2
            exit 1
        fi
        local example="${REPO_ROOT}/docker/env.staging.example"
        if [ ! -f "$example" ]; then
            echo "FATAL: modelo ausente: $example" >&2
            exit 1
        fi
        umask 077
        sed \
            -e "s|^APP_KEY=.*|APP_KEY=${app_key}|" \
            -e "s|^DB_PASSWORD=.*|DB_PASSWORD=${db_pass}|" \
            -e "s|^MYSQL_ROOT_PASSWORD=.*|MYSQL_ROOT_PASSWORD=${root_pass}|" \
            -e "s|^REDIS_PASSWORD=.*|REDIS_PASSWORD=${redis_pass}|" \
            -e "s|^BACKUP_ARCHIVE_PASSWORD=.*|BACKUP_ARCHIVE_PASSWORD=${backup_pass}|" \
            -e "s|^REVERB_APP_SECRET=.*|REVERB_APP_SECRET=${reverb_secret}|" \
            "$example" >"$CANONICAL_ENV"
        chmod 600 "$CANONICAL_ENV" 2>/dev/null || true
        echo "OK: credenciais escritas em $CANONICAL_ENV (APP_KEY e senhas exclusivas)."
        echo "Revise REVERB_APP_KEY alinhado ao bundle Vite da imagem web."
        return 0
    fi

    cat <<EOF
# Colar em docker/.env.staging (valores gerados $(date -Iseconds 2>/dev/null || date))
APP_KEY=${app_key}
DB_PASSWORD=${db_pass}
MYSQL_ROOT_PASSWORD=${root_pass}
REDIS_PASSWORD=${redis_pass}
BACKUP_ARCHIVE_PASSWORD=${backup_pass}
REVERB_APP_SECRET=${reverb_secret}
EOF
}

cmd_status() {
    require_staging_guards_or_exit
    cd "$REPO_ROOT"
    "${COMPOSE[@]}" ps
}

cmd_logs() {
    require_staging_guards_or_exit
    local svc="${1:-php}"
    cd "$REPO_ROOT"
    "${COMPOSE[@]}" logs -f --tail=100 "$svc"
}

cmd_ingress_preflight() {
    export STAGING_COMPOSE_PROJECT_NAME="${STAGING_COMPOSE_PROJECT_NAME:-nexshape-staging-1}"
    bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" preflight
}

cmd_ingress_pre_install() {
    export NEXSHAPE_STAGING_INGRESS=1
    export STAGING_COMPOSE_PROJECT_NAME="${STAGING_COMPOSE_PROJECT_NAME:-nexshape-staging-1}"
    bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" pre-install
}

main() {
    cmd="${1:-}"
    case "$cmd" in
        init) cmd_init ;;
        validate) cmd_validate ;;
        validate-config) cmd_validate_config ;;
        generate-env) shift || true; cmd_generate_env "${1:-}" ;;
        rollback) cmd_rollback ;;
        status) cmd_status ;;
        logs) cmd_logs "${2:-php}" ;;
        ingress-preflight) cmd_ingress_preflight ;;
        ingress-pre-install) cmd_ingress_pre_install ;;
        -h|--help|help|"") usage ;;
        *) echo "comando desconhecido: $cmd" >&2; usage; exit 1 ;;
    esac
}

main "$@"