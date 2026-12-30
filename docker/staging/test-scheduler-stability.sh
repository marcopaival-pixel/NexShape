#!/usr/bin/env bash
# Coleta métricas do scheduler por N minutos (VPS/lab). Não faz deploy nem prune.
set -euo pipefail

DURATION_MIN="${1:-60}"
INTERVAL_SEC="${2:-60}"
COMPOSE_FILES=(
  -f docker/compose.staging.yaml
  -f docker/compose.staging.resource-limits.yaml
)
ENV_FILE="docker/.env.staging"
PROJECT="nexshape-staging-1"
OUT_DIR="${NEXSHAPE_STABILITY_EVIDENCE:-./NEXSHAPE_STABILITY_EVIDENCE}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
REPORT="${OUT_DIR}/scheduler-stability-${STAMP}.tsv"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "ERRO: ${ENV_FILE} ausente" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
echo -e "ts\tscheduler_mem_mb\tscheduler_pids\tphp_processes\tpulse_containers\toom_events" >"$REPORT"

end_epoch=$(( $(date +%s) + DURATION_MIN * 60 ))

collect() {
  local ts mem pids php_procs pulse_ct oom_ct
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  cid="$(docker compose --env-file "$ENV_FILE" -p "$PROJECT" "${COMPOSE_FILES[@]}" ps -q scheduler 2>/dev/null || true)"
  if [[ -z "$cid" ]]; then
    echo "${ts}\tNA\tNA\tNA\t0\t0" >>"$REPORT"
    return
  fi
  mem="$(docker stats --no-stream --format '{{.MemUsage}}' "$cid" | awk '{print $1}')"
  pids="$(docker exec "$cid" sh -c 'ls -1 /proc | grep -E "^[0-9]+$" | wc -l' 2>/dev/null || echo NA)"
  php_procs="$(docker exec "$cid" sh -c 'pgrep -af php 2>/dev/null | wc -l' 2>/dev/null || echo NA)"
  pulse_ct="$(docker compose --env-file "$ENV_FILE" -p "$PROJECT" "${COMPOSE_FILES[@]}" ps pulse 2>/dev/null | grep -c pulse || true)"
  oom_ct="$(dmesg 2>/dev/null | tail -n 200 | grep -ci 'out of memory' || echo 0)"
  echo -e "${ts}\t${mem}\t${pids}\t${php_procs}\t${pulse_ct}\t${oom_ct}" >>"$REPORT"
}

echo "Coletando por ${DURATION_MIN} min (intervalo ${INTERVAL_SEC}s) → ${REPORT}"
while [[ $(date +%s) -lt $end_epoch ]]; do
  collect
  sleep "$INTERVAL_SEC"
done

echo "Critérios sugeridos de aprovação VPS:"
echo "  - scheduler_mem_mb estável (< 400 MiB após warm-up)"
echo "  - scheduler_pids < 32 sustentado"
echo "  - php_processes não cresce monotonicamente"
echo "  - pulse_containers <= 1 (profile pulse) ou 0 (ingest storage)"
echo "  - oom_events não aumenta"