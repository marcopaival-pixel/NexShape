#!/usr/bin/env bash
# Operações staging 1 — homologação C1–C15 (VPS). Não toca produção.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
COMPOSE_FILE="${REPO_ROOT}/docker/compose.staging.yaml"
ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
EVIDENCE_DIR="${NEXSHAPE_STAGING_EVIDENCE:-/root/nexshape-security/staging-homolog-$(date +%Y%m%d)}"
COMPOSE=(docker compose -f "$COMPOSE_FILE" --env-file "$ENV_FILE")

usage() {
    cat <<'EOF'
Uso: docker/staging/staging-ops.sh <comando>

Comandos:
  init        Sobe stack staging 1, migrations e seed sintético
  validate    Smoke tests infra + Laravel (gravar em EVIDENCE_DIR)
  rollback    Para containers e remove volumes staging (dados de teste)
  status      docker compose ps + health
  logs        tail php/web (opcional: serviço como 2º arg)

Variáveis:
  NEXSHAPE_STAGING_ENV_FILE   default: docker/.env.staging
  NEXSHAPE_STAGING_EVIDENCE     default: /root/nexshape-security/staging-homolog-YYYYMMDD
EOF
}

require_env() {
    if [ ! -f "$ENV_FILE" ]; then
        echo "FATAL: missing $ENV_FILE — cp docker/env.staging.example docker/.env.staging" >&2
        exit 1
    fi
    if grep -q '^APP_KEY=$' "$ENV_FILE" 2>/dev/null || ! grep -q '^APP_KEY=.' "$ENV_FILE"; then
        echo "FATAL: defina APP_KEY exclusiva em $ENV_FILE" >&2
        exit 1
    fi
}

cmd_init() {
    require_env
    cd "$REPO_ROOT"
    "${COMPOSE[@]}" up -d --wait
    "${COMPOSE[@]}" exec -T php php artisan migrate --force
    "${COMPOSE[@]}" exec -T php php artisan db:seed --class=DatabaseSeeder --force
    "${COMPOSE[@]}" exec -T php php artisan config:cache
    echo "OK: staging 1 iniciado. HTTP 127.0.0.1:$(grep -E '^STAGING_HTTP_PORT=' "$ENV_FILE" | cut -d= -f2 || echo 18081)"
}

cmd_validate() {
    require_env
    mkdir -p "$EVIDENCE_DIR"
    cd "$REPO_ROOT"
    {
        echo "=== staging validate $(date -Iseconds) ==="
        "${COMPOSE[@]}" ps
        echo "--- php artisan about ---"
        "${COMPOSE[@]}" exec -T php php artisan about
        echo "--- health /up ---"
        "${COMPOSE[@]}" exec -T web wget -qO- http://127.0.0.1/up || true
        echo "--- redis ping ---"
        "${COMPOSE[@]}" exec -T redis redis-cli -a "$(grep '^REDIS_PASSWORD=' "$ENV_FILE" | cut -d= -f2-)" ping
        echo "--- mysql ping ---"
        "${COMPOSE[@]}" exec -T mysql mysqladmin ping -h 127.0.0.1 -u root -p"$(grep '^MYSQL_ROOT_PASSWORD=' "$ENV_FILE" | cut -d= -f2-)"
        echo "--- opcache ---"
        "${COMPOSE[@]}" exec -T php php -r 'var_export(opcache_get_status(false)["opcache_enabled"]??null); echo "\n";'
    } | tee "$EVIDENCE_DIR/infra-smoke.txt"
    echo "Evidências em $EVIDENCE_DIR (complementar C1–C14 manualmente)"
}

cmd_rollback() {
    require_env
    cd "$REPO_ROOT"
    read -r -p "Remove volumes staging 1 (dados de teste)? [y/N] " ans
    case "$ans" in
        y|Y) "${COMPOSE[@]}" down -v ;;
        *) "${COMPOSE[@]}" down ;;
    esac
}

cmd_status() {
    require_env
    cd "$REPO_ROOT"
    "${COMPOSE[@]}" ps
}

cmd_logs() {
    require_env
  svc="${1:-php}"
    cd "$REPO_ROOT"
    "${COMPOSE[@]}" logs -f --tail=100 "$svc"
}

main() {
    cmd="${1:-}"
    case "$cmd" in
        init) cmd_init ;;
        validate) cmd_validate ;;
        rollback) cmd_rollback ;;
        status) cmd_status ;;
        logs) cmd_logs "${2:-php}" ;;
        -h|--help|help|"") usage ;;
        *) echo "comando desconhecido: $cmd" >&2; usage; exit 1 ;;
    esac
}

main "$@"