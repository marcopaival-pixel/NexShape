#!/usr/bin/env bash
# Teste de estabilidade do scheduler (VPS/lab) — mínimo 60 min, amostragem 60 s.
# Não faz deploy, prune nem altera volumes.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DURATION_MIN="${1:-60}"
INTERVAL_SEC="${2:-60}"

if [ "$DURATION_MIN" -lt 60 ]; then
  echo "ERRO: duração mínima 60 minutos (recebido: ${DURATION_MIN})" >&2
  exit 2
fi
if [ "$INTERVAL_SEC" -ne 60 ]; then
  echo "AVISO: intervalo recomendado 60 s (usando ${INTERVAL_SEC})" >&2
fi

ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
PROJECT="${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}"
OUT_DIR="${NEXSHAPE_STABILITY_EVIDENCE:-${REPO_ROOT}/NEXSHAPE_STABILITY_EVIDENCE}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="${OUT_DIR}/scheduler-stability-${STAMP}"
REPORT="${RUN_DIR}/samples.tsv"
SUMMARY="${RUN_DIR}/summary.txt"

# shellcheck source=docker/staging/staging-compose-lib.sh
. "${REPO_ROOT}/docker/staging/staging-compose-lib.sh"
export NEXSHAPE_STAGING_PROJECT="$PROJECT"
export ENV_FILE
staging_compose_build_cmd
COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )

if [ ! -f "$ENV_FILE" ]; then
  echo "ERRO: ${ENV_FILE} ausente" >&2
  exit 1
fi

mkdir -p "$RUN_DIR"
: >"$SUMMARY"

PULSE_DRIVER="$(grep -E '^PULSE_INGEST_DRIVER=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '\"' || true)"
PULSE_DRIVER="${PULSE_DRIVER:-storage}"

echo -e "ts\tscheduler_mem_mib\tscheduler_cpu_pct\tscheduler_pids\tphp_cmd_count\tschedule_run_count\tpulse_work_count\tunhealthy_services\toom_delta" >"$REPORT"

end_epoch=$(( $(date +%s) + DURATION_MIN * 60 ))
initial_oom="$(dmesg 2>/dev/null | grep -ci 'out of memory' || true)"
samples=0
max_pids=0
max_php=0
max_schedule_run=0
max_pulse_work=0
fail_reasons=()

mem_mib_from_stats() {
  docker stats --no-stream --format '{{.MemUsage}}' "$1" 2>/dev/null | awk -F' / ' '{
    v=$1
    if (v ~ /GiB/) { sub(/GiB/,"",v); printf "%.0f", v*1024; next }
    if (v ~ /MiB/) { sub(/MiB/,"",v); printf "%.0f", v; next }
    print 0
  }'
}

cpu_pct_from_stats() {
  docker stats --no-stream --format '{{.CPUPerc}}' "$1" 2>/dev/null | tr -d '%'
}

count_in_scheduler() {
  local cid="$1" pattern="$2"
  docker exec "$cid" sh -c "pgrep -af '$pattern' 2>/dev/null | wc -l" 2>/dev/null || echo 0
}

collect_unhealthy() {
  local n=0 h
  while read -r _ h; do
    [ -z "${h:-}" ] && continue
    case "${h,,}" in
      healthy|"") ;;
      *) n=$((n + 1)) ;;
    esac
  done < <("${COMPOSE[@]}" ps --format '{{.Service}} {{.Health}}' 2>/dev/null || true)
  echo "$n"
}

collect() {
  local ts cid mem cpu pids php_cnt sch_run pulse_w unhealthy oom_now oom_delta
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  cid="$("${COMPOSE[@]}" ps -q scheduler 2>/dev/null || true)"
  if [ -z "$cid" ]; then
    fail_reasons+=("scheduler container ausente em ${ts}")
    echo -e "${ts}\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t0" >>"$REPORT"
    return
  fi
  mem="$(mem_mib_from_stats "$cid")"
  cpu="$(cpu_pct_from_stats "$cid")"
  pids="$(docker exec "$cid" sh -c 'ls -1 /proc 2>/dev/null | grep -E "^[0-9]+$" | wc -l' || echo NA)"
  php_cnt="$(count_in_scheduler "$cid" 'php')"
  sch_run="$(count_in_scheduler "$cid" 'schedule:run')"
  pulse_w="$(count_in_scheduler "$cid" 'pulse:work')"
  unhealthy="$(collect_unhealthy)"
  oom_now="$(dmesg 2>/dev/null | grep -ci 'out of memory' || echo 0)"
  oom_delta=$((oom_now - initial_oom))

  echo -e "${ts}\t${mem}\t${cpu}\t${pids}\t${php_cnt}\t${sch_run}\t${pulse_w}\t${unhealthy}\t${oom_delta}" >>"$REPORT"

  [ "$pids" != NA ] && [ "$pids" -gt "$max_pids" ] && max_pids=$pids
  [ "$php_cnt" -gt "$max_php" ] && max_php=$php_cnt
  [ "$sch_run" -gt "$max_schedule_run" ] && max_schedule_run=$sch_run
  [ "$pulse_w" -gt "$max_pulse_work" ] && max_pulse_work=$pulse_w

  samples=$((samples + 1))
}

echo "Coleta ${DURATION_MIN} min / ${INTERVAL_SEC}s → ${RUN_DIR}" | tee -a "$SUMMARY"
echo "Compose project: ${PROJECT}" | tee -a "$SUMMARY"
echo "PULSE_INGEST_DRIVER=${PULSE_DRIVER}" | tee -a "$SUMMARY"

while [ "$(date +%s)" -lt "$end_epoch" ]; do
  collect
  sleep "$INTERVAL_SEC"
done

# Critérios objetivos
exit_code=0
if [ "$samples" -lt 60 ]; then
  fail_reasons+=("amostras insuficientes: ${samples} (esperado >= 60 com intervalo 60s)")
  exit_code=1
fi
if [ "$max_pids" -gt 32 ]; then
  fail_reasons+=("scheduler PIDs máximo ${max_pids} > 32")
  exit_code=1
fi
if [ "$max_schedule_run" -gt 3 ]; then
  fail_reasons+=("schedule:run simultâneos máximo ${max_schedule_run} > 3")
  exit_code=1
fi
if [ "$PULSE_DRIVER" = "storage" ] && [ "$max_pulse_work" -gt 0 ]; then
  fail_reasons+=("pulse:work detectado com ingest storage (máx ${max_pulse_work})")
  exit_code=1
fi
final_oom="$(dmesg 2>/dev/null | grep -ci 'out of memory' || echo 0)"
if [ "$((final_oom - initial_oom))" -gt 0 ]; then
  fail_reasons+=("novos eventos OOM no kernel: +$((final_oom - initial_oom))")
  exit_code=1
fi

{
  echo "samples=${samples}"
  echo "max_pids=${max_pids}"
  echo "max_php=${max_php}"
  echo "max_schedule_run=${max_schedule_run}"
  echo "max_pulse_work=${max_pulse_work}"
  echo "exit_code=${exit_code}"
} >>"$SUMMARY"

if [ "${#fail_reasons[@]}" -gt 0 ]; then
  echo "FALHA:" | tee -a "$SUMMARY"
  printf ' - %s\n' "${fail_reasons[@]}" | tee -a "$SUMMARY"
else
  echo "PASS: critérios de estabilidade satisfeitos" | tee -a "$SUMMARY"
fi

exit "$exit_code"