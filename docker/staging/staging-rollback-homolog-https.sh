#!/usr/bin/env bash
# Rollback homolog HTTPS (VPS) — não apaga volumes, não restaura backup completo do proxy.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
ENV_BACKUP="${NEXSHAPE_STAGING_ENV_ROLLBACK:-}"

if [ -z "$ENV_BACKUP" ] || [ ! -f "$ENV_BACKUP" ]; then
    echo "FATAL: defina NEXSHAPE_STAGING_ENV_ROLLBACK com backup do .env.staging anterior" >&2
    exit 1
fi

echo "==> 1) Remover rota Traefik staging"
bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" rollback-traefik

echo "==> 2) Desligar proxy da rede ingress (opcional)"
bash "${REPO_ROOT}/docker/staging/staging-ingress.sh" disconnect-proxy || true

echo "==> 3) Restaurar .env.staging"
cp -a "$ENV_BACKUP" "$ENV_FILE"
chmod 600 "$ENV_FILE"

echo "==> 4) Compose sem ingress + tags anteriores no .env"
export NEXSHAPE_STAGING_INGRESS=0
cd "$REPO_ROOT"
docker compose -p nexshape-staging-1 \
    -f docker/compose.staging.yaml \
    -f docker/compose.staging.network-internal.yaml \
    -f docker/compose.staging.resource-limits.yaml \
    --env-file "$ENV_FILE" \
    up -d --no-deps web reverb php queue scheduler

echo "==> 5) config:cache"
docker compose -p nexshape-staging-1 \
    -f docker/compose.staging.yaml \
    -f docker/compose.staging.network-internal.yaml \
    -f docker/compose.staging.resource-limits.yaml \
    --env-file "$ENV_FILE" \
    exec -T php php artisan config:cache --no-interaction

echo "==> 6) Smoke"
bash "${REPO_ROOT}/docker/staging/staging-ops.sh" status
echo "OK: rollback — validar túnel SSH 127.0.0.1:18081"