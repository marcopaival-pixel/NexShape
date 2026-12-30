#!/usr/bin/env bash
# Rollback homolog HTTPS (VPS) — não apaga volumes, imagens nem backups.
# Nunca reactivar scheduler com pulse:work agendado na imagem restaurada.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
ENV_BACKUP="${NEXSHAPE_STAGING_ENV_ROLLBACK:-}"

if [ -z "$ENV_BACKUP" ] || [ ! -f "$ENV_BACKUP" ]; then
    echo "FATAL: defina NEXSHAPE_STAGING_ENV_ROLLBACK com backup do .env.staging anterior" >&2
    exit 1
fi

# shellcheck source=docker/staging/staging-compose-lib.sh
. "${REPO_ROOT}/docker/staging/staging-compose-lib.sh"
export STAGING_REPO_ROOT="$REPO_ROOT"
STAGING_COMPOSE_PROJECT_NAME="${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}"
PROJECT_NAME="$STAGING_COMPOSE_PROJECT_NAME"
# shellcheck source=docker/staging/staging-guards.sh
. "${REPO_ROOT}/docker/staging/staging-guards.sh"
staging_admin_entry_init
export NEXSHAPE_STAGING_INGRESS=0

echo "==> 1) Remover rota Traefik staging"
bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" rollback-traefik

echo "==> 2) Desligar proxy da rede ingress (opcional)"
set +e
bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" disconnect-proxy
set -e

echo "==> 3) Restaurar .env.staging"
cp -a "$ENV_BACKUP" "$ENV_FILE"
chmod 600 "$ENV_FILE"

echo "==> 4) Parar scheduler corrigido (preservar demais serviços)"
export ENV_FILE
staging_admin_build_compose_cmd
COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )
"${COMPOSE[@]}" stop scheduler

PULSE_DRIVER="$(grep -E '^PULSE_INGEST_DRIVER=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '\"' || true)"
PULSE_DRIVER="${PULSE_DRIVER:-storage}"
SCHEDULER_SAFE="${NEXSHAPE_STAGING_ROLLBACK_SCHEDULER_SAFE:-}"

if [ "$SCHEDULER_SAFE" != "1" ]; then
    echo "AVISO: scheduler permanece parado até NEXSHAPE_STAGING_ROLLBACK_SCHEDULER_SAFE=1 e schedule:list sem pulse:work."
    echo "       Subir manualmente: docker/staging/staging-ops.sh status"
fi

echo "==> 5) Compose sem ingress + tags anteriores no .env"
cd "$REPO_ROOT"
SERVICES=(web reverb php queue)
if [ "$SCHEDULER_SAFE" = "1" ] && [ "${PULSE_DRIVER,,}" != storage ]; then
    SERVICES+=(scheduler)
elif [ "$SCHEDULER_SAFE" = "1" ] && [ "${PULSE_DRIVER,,}" = storage ]; then
    echo "==> Validar schedule antes de subir scheduler..."
    if "${COMPOSE[@]}" run --rm --no-deps php php artisan schedule:list 2>/dev/null | grep -qi 'pulse:work'; then
        echo "FATAL: imagem restaurada contém pulse:work agendado — manter scheduler parado" >&2
        exit 1
    fi
    SERVICES+=(scheduler)
fi

"${COMPOSE[@]}" up -d --no-deps "${SERVICES[@]}"

echo "==> 6) config:cache"
"${COMPOSE[@]}" exec -T php php artisan config:cache --no-interaction

echo "==> 7) Smoke"
bash "${REPO_ROOT}/docker/staging/staging-ops.sh" status
echo "OK: rollback — validar túnel SSH 127.0.0.1:18081; scheduler só se SCHEDULER_SAFE=1"