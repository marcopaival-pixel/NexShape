#!/usr/bin/env bash
# Teste de estabilidade do scheduler (VPS/lab) — mínimo 60 min, amostragem 60 s.
# Exit: 0 PASS | 1 FAIL | 2 INTERRUPTED | 3 INCONCLUSIVE
# Não faz deploy, prune nem altera volumes.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
DURATION_MIN="${1:-60}"
INTERVAL_SEC="${2:-60}"

# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${REPO_ROOT}/docker/staging/scheduler-stability-lib.sh"
stability_validate_args "$DURATION_MIN" "$INTERVAL_SEC"

ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
STAGING_COMPOSE_PROJECT_NAME="${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}"
PROJECT="$STAGING_COMPOSE_PROJECT_NAME"
OUT_DIR="${NEXSHAPE_STABILITY_EVIDENCE:-${REPO_ROOT}/NEXSHAPE_STABILITY_EVIDENCE}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="${OUT_DIR}/scheduler-stability-${STAMP}"
REPORT="${RUN_DIR}/samples.tsv"
SUMMARY_TXT="${RUN_DIR}/summary.txt"
SUMMARY_JSON="${RUN_DIR}/summary.json"
FINAL_TXT="${RUN_DIR}/report.txt"
HOSTCONFIG_JSON="${RUN_DIR}/scheduler-hostconfig.json"
META_JSON="${RUN_DIR}/meta.json"

# shellcheck source=docker/staging/staging-compose-lib.sh
. "${REPO_ROOT}/docker/staging/staging-compose-lib.sh"
export STAGING_REPO_ROOT="$REPO_ROOT"
# shellcheck source=docker/staging/staging-guards.sh
. "${REPO_ROOT}/docker/staging/staging-guards.sh"
PROJECT_NAME="$PROJECT"
staging_admin_entry_init
export ENV_FILE
staging_admin_build_compose_cmd
COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )

if [ ! -f "$ENV_FILE" ]; then
  echo "ERRO: ${ENV_FILE} ausente" >&2
  exit 1
fi

mkdir -p "$RUN_DIR"
: >"$SUMMARY_TXT"

PULSE_DRIVER="$(grep -E '^PULSE_INGEST_DRIVER=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '\"' || true)"
PULSE_DRIVER="${PULSE_DRIVER:-storage}"
PULSE_DRIVER="${PULSE_DRIVER,,}"

INTERRUPTED=0
trap 'INTERRUPTED=1; echo "INTERRUPTED em $(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$SUMMARY_TXT"' INT TERM

initial_oom="$(stability_oom_baseline_count)"
samples=0
collection_errors=0
fail_reasons=()

declare -A INITIAL_CIDS=()
declare -A INITIAL_RESTARTS=()
declare -A INITIAL_LIMITS_OK=()

container_replacements=0
eval_schedule_work_min=-1
eval_schedule_work_max=-1
eval_schedule_run_peak=0
eval_schedule_run_peak_samples=0
eval_pulse_work_max=0
eval_pulse_containers_max=0
eval_unhealthy_max=0
eval_scheduler_unhealthy=0
eval_pids_hard_max=0
eval_pids_spike_samples=0
eval_mem_spike_samples=0
eval_mem_sustained_fail=0
eval_restart_delta=0
eval_limits_ok=1
eval_network_ok=1

record_service_baseline() {
  local svc cid rest
  for svc in "${STABILITY_REQUIRED_SERVICES[@]}"; do
    cid="$(stability_compose_service_id COMPOSE "$svc")"
    if [ -z "$cid" ]; then
      fail_reasons+=("serviço obrigatório ausente no início: ${svc}")
      collection_errors=$((collection_errors + 1))
      INITIAL_CIDS[$svc]=""
      INITIAL_RESTARTS[$svc]="NA"
      continue
    fi
    INITIAL_CIDS[$svc]="$cid"
    rest="$(stability_restart_count "$cid")"
    INITIAL_RESTARTS[$svc]="$rest"
  done
}

echo -e "ts\tscheduler_cid\tscheduler_mem_mib\tscheduler_cpu_pct\tscheduler_pids\tscheduler_threads\tschedule_work\tschedule_run\tpulse_work\tpulse_containers\tunhealthy_services\tcollection_error\thost_mem\trc_delta\toom_delta" >"$REPORT"

{
  echo "Coleta ${DURATION_MIN} min / ${INTERVAL_SEC}s → ${RUN_DIR}"
  echo "Compose project: ${PROJECT}"
  echo "PULSE_INGEST_DRIVER=${PULSE_DRIVER}"
  echo "oom_baseline=${initial_oom}"
} | tee -a "$SUMMARY_TXT"

record_service_baseline

sched_cid="$(stability_compose_service_id COMPOSE scheduler)"
if [ -n "$sched_cid" ]; then
  if stability_record_hostconfig_json "$sched_cid" "$HOSTCONFIG_JSON"; then
    SCHEDULER_MEM_LIMIT_MIB="${SCHEDULER_MEM_LIMIT_MIB:-512}"
    SCHEDULER_PIDS_LIMIT="${SCHEDULER_PIDS_LIMIT:-64}"
    if ! bash "${REPO_ROOT}/docker/staging/validate-docker-hostconfig.sh" \
        "$sched_cid" "$SCHEDULER_PIDS_LIMIT" "$SCHEDULER_MEM_LIMIT_MIB" >>"$SUMMARY_TXT" 2>&1; then
      eval_limits_ok=0
    fi
  else
    eval_limits_ok=0
    collection_errors=$((collection_errors + 1))
  fi
else
  eval_limits_ok=0
fi

if ! stability_verify_backend_internal >>"$SUMMARY_TXT" 2>&1; then
  eval_network_ok=0
fi

end_epoch=$(( $(date +%s) + DURATION_MIN * 60 ))

collect_sample() {
  local ts cid mem cpu pids threads sw sr pw pulse_n unhealthy host_mem oom_d coll_err sched_health
  local -a health_lines=()
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  coll_err=0

  cid="$(stability_compose_service_id COMPOSE scheduler)"
  if [ -z "$cid" ]; then
    fail_reasons+=("scheduler container ausente em ${ts}")
    coll_err=1
    echo -e "${ts}\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t1\tNA\tNA\tNA" >>"$REPORT"
    collection_errors=$((collection_errors + 1))
    samples=$((samples + 1))
    return
  fi

  if [ -n "${INITIAL_CIDS[scheduler]:-}" ] && [ "$cid" != "${INITIAL_CIDS[scheduler]}" ]; then
    container_replacements=$((container_replacements + 1))
    fail_reasons+=("scheduler substituído: ${INITIAL_CIDS[scheduler]} → ${cid} em ${ts}")
  fi

  mem="$(stability_mem_mib_from_stats "$cid")"
  cpu="$(stability_cpu_pct_from_stats "$cid")"
  pids="$(stability_pids_in_container "$cid")"
  threads="$(stability_threads_in_container "$cid")"
  sw="$(stability_count_artisan "$cid" 'schedule:work')"
  sr="$(stability_count_artisan "$cid" 'schedule:run')"
  pw="$(stability_count_artisan "$cid" 'pulse:work')"
  pulse_n="$(stability_pulse_container_count "$PROJECT")"
  host_mem="$(stability_host_mem_snapshot)"

  for v in mem cpu pids threads sw sr pw; do
    if [ "${!v}" = NA ]; then
      coll_err=1
    fi
  done

  unhealthy=0
  sched_health="healthy"
  while IFS=$'\t' read -r svc h st; do
    [ -z "${svc:-}" ] && continue
    case "${h,,}" in
      healthy|"") ;;
      *)
        unhealthy=$((unhealthy + 1))
        [ "$svc" = scheduler ] && sched_health="$h"
        ;;
    esac
  done < <(stability_service_health_rows COMPOSE)

  oom_d="$(stability_oom_delta "$initial_oom")"

  echo -e "${ts}\t${cid}\t${mem}\t${cpu}\t${pids}\t${threads}\t${sw}\t${sr}\t${pw}\t${pulse_n}\t${unhealthy}\t${coll_err}\t${host_mem}\t0\t${oom_d}" >>"$REPORT"

  if [ "$coll_err" -eq 1 ]; then
    collection_errors=$((collection_errors + 1))
  fi

  # Métricas pós warm-up
  if [ "$samples" -ge "$STABILITY_WARMUP_SAMPLES" ]; then
    [ "$sched_health" != "healthy" ] && eval_scheduler_unhealthy=$((eval_scheduler_unhealthy + 1))

    if [ "$sw" != NA ]; then
      if [ "$eval_schedule_work_min" -lt 0 ] || [ "$sw" -lt "$eval_schedule_work_min" ]; then
        eval_schedule_work_min=$sw
      fi
      if [ "$eval_schedule_work_max" -lt 0 ] || [ "$sw" -gt "$eval_schedule_work_max" ]; then
        eval_schedule_work_max=$sw
      fi
    fi
    if [ "$sr" != NA ]; then
      [ "$sr" -gt "$eval_schedule_run_peak" ] && eval_schedule_run_peak=$sr
      if [ "$sr" -ge "$STABILITY_SCHEDULE_RUN_PEAK_MAX" ]; then
        eval_schedule_run_peak_samples=$((eval_schedule_run_peak_samples + 1))
      fi
    fi
    if [ "$pw" != NA ] && [ "$pw" -gt "$eval_pulse_work_max" ]; then
      eval_pulse_work_max=$pw
    fi
    [ "$pulse_n" -gt "$eval_pulse_containers_max" ] && eval_pulse_containers_max=$pulse_n
    [ "$unhealthy" -gt "$eval_unhealthy_max" ] && eval_unhealthy_max=$unhealthy

    if [ "$pids" != NA ]; then
      [ "$pids" -gt "$eval_pids_hard_max" ] && eval_pids_hard_max=$pids
      if [ "$pids" -gt "$STABILITY_SCHEDULER_PIDS_MAX" ]; then
        eval_pids_spike_samples=$((eval_pids_spike_samples + 1))
      fi
    fi
    if [ "$mem" != NA ]; then
      if [ "$mem" -gt "$STABILITY_SCHEDULER_MEM_SPIKE_MIB" ]; then
        eval_mem_sustained_fail=1
      elif [ "$mem" -gt "$STABILITY_SCHEDULER_MEM_MIB_MAX" ]; then
        eval_mem_spike_samples=$((eval_mem_spike_samples + 1))
      fi
    fi
  else
    # Durante warm-up ainda rastrear schedule:work
    if [ "$sw" != NA ]; then
      if [ "$eval_schedule_work_min" -lt 0 ] || [ "$sw" -lt "$eval_schedule_work_min" ]; then
        eval_schedule_work_min=$sw
      fi
      if [ "$eval_schedule_work_max" -lt 0 ] || [ "$sw" -gt "$eval_schedule_work_max" ]; then
        eval_schedule_work_max=$sw
      fi
    fi
  fi

  samples=$((samples + 1))
}

while [ "$(date +%s)" -lt "$end_epoch" ] && [ "$INTERRUPTED" -eq 0 ]; do
  collect_sample
  sleep "$INTERVAL_SEC"
done

# Reinicializações
for svc in "${STABILITY_REQUIRED_SERVICES[@]}"; do
  local_cid="$(stability_compose_service_id COMPOSE "$svc")"
  [ -z "$local_cid" ] && continue
  rest_now="$(stability_restart_count "$local_cid")"
  rest_base="${INITIAL_RESTARTS[$svc]:-0}"
  if [[ "$rest_now" =~ ^[0-9]+$ ]] && [[ "$rest_base" =~ ^[0-9]+$ ]]; then
  if [ "$rest_now" -gt "$rest_base" ]; then
      eval_restart_delta=$((eval_restart_delta + rest_now - rest_base))
    fi
  fi
  if [ -n "${INITIAL_CIDS[$svc]:-}" ] && [ "$local_cid" != "${INITIAL_CIDS[$svc]}" ]; then
    container_replacements=$((container_replacements + 1))
  fi
done

final_oom_d="$(stability_oom_delta "$initial_oom")"

STABILITY_EVAL_MEM_SPIKE_SAMPLES=$eval_mem_spike_samples
STABILITY_EVAL_MEM_SUSTAINED_FAIL=$eval_mem_sustained_fail
STABILITY_EVAL_PIDS_SPIKE_SAMPLES=$eval_pids_spike_samples
STABILITY_EVAL_PIDS_HARD_MAX=$eval_pids_hard_max
STABILITY_EVAL_SCHEDULE_WORK_MIN=$eval_schedule_work_min
STABILITY_EVAL_SCHEDULE_WORK_MAX=$eval_schedule_work_max
STABILITY_EVAL_SCHEDULE_RUN_PEAK=$eval_schedule_run_peak
STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES=$eval_schedule_run_peak_samples
STABILITY_EVAL_PULSE_WORK_MAX=$eval_pulse_work_max
STABILITY_EVAL_PULSE_CONTAINERS_MAX=$eval_pulse_containers_max
STABILITY_EVAL_OOM_DELTA=$final_oom_d
STABILITY_EVAL_UNHEALTHY_MAX=$eval_unhealthy_max
STABILITY_EVAL_RESTART_DELTA=$eval_restart_delta
STABILITY_EVAL_CONTAINER_REPLACEMENTS=$container_replacements
STABILITY_EVAL_SCHEDULER_UNHEALTHY=$eval_scheduler_unhealthy
STABILITY_EVAL_LIMITS_OK=$eval_limits_ok
STABILITY_EVAL_NETWORK_OK=$eval_network_ok

stability_finalize_verdict "$PULSE_DRIVER" "$samples" "$collection_errors" "$INTERRUPTED" fail_reasons

{
  echo "verdict=${STABILITY_VERDICT}"
  echo "exit_code=${STABILITY_VERDICT_CODE}"
  echo "samples=${samples}"
  echo "collection_errors=${collection_errors}"
  echo "schedule_work_min=${eval_schedule_work_min}"
  echo "schedule_work_max=${eval_schedule_work_max}"
  echo "schedule_run_peak=${eval_schedule_run_peak}"
  echo "pulse_work_max=${eval_pulse_work_max}"
  echo "pids_hard_max=${eval_pids_hard_max}"
  echo "oom_delta=${final_oom_d}"
  echo "restart_delta=${eval_restart_delta}"
  echo "container_replacements=${container_replacements}"
} >>"$SUMMARY_TXT"

FAIL_REASONS_JSON="$(printf '%s\n' "${fail_reasons[@]}" | python3 -c 'import json,sys; print(json.dumps([l.strip() for l in sys.stdin if l.strip()]))')"
export STABILITY_VERDICT STABILITY_VERDICT_CODE PULSE_DRIVER samples collection_errors
export eval_schedule_work_min eval_schedule_work_max eval_schedule_run_peak eval_pulse_work_max
export eval_pids_hard_max final_oom_d eval_restart_delta FAIL_REASONS_JSON container_replacements
python3 - "$SUMMARY_JSON" <<'PY' || collection_errors=$((collection_errors + 1))
import json, os, sys
path = sys.argv[1]
data = {
    "verdict": os.environ["STABILITY_VERDICT"],
    "exit_code": int(os.environ["STABILITY_VERDICT_CODE"]),
    "samples": int(os.environ["samples"]),
    "collection_errors": int(os.environ["collection_errors"]),
    "pulse_ingest_driver": os.environ["PULSE_DRIVER"],
    "container_replacements": int(os.environ["container_replacements"]),
    "metrics": {
        "schedule_work_min": int(os.environ["eval_schedule_work_min"]),
        "schedule_work_max": int(os.environ["eval_schedule_work_max"]),
        "schedule_run_peak": int(os.environ["eval_schedule_run_peak"]),
        "pulse_work_max": int(os.environ["eval_pulse_work_max"]),
        "scheduler_pids_max": int(os.environ["eval_pids_hard_max"]),
        "oom_delta": os.environ["final_oom_d"],
        "restart_delta": int(os.environ["eval_restart_delta"]),
    },
    "fail_reasons": json.loads(os.environ["FAIL_REASONS_JSON"]),
}
with open(path, "w", encoding="utf-8") as f:
    json.dump(data, f, indent=2)
PY

{
  echo "=== Relatório estabilidade scheduler ==="
  echo "Veredito: ${STABILITY_VERDICT} (exit ${STABILITY_VERDICT_CODE})"
  echo "Diretório: ${RUN_DIR}"
  echo "Amostras: ${samples} (warm-up ${STABILITY_WARMUP_SAMPLES})"
  echo "Pulse driver: ${PULSE_DRIVER}"
  if [ "${#fail_reasons[@]}" -gt 0 ]; then
    echo "Motivos:"
    printf ' - %s\n' "${fail_reasons[@]}"
  fi
} | tee "$FINAL_TXT" >>"$SUMMARY_TXT"

if [ "${#fail_reasons[@]}" -gt 0 ]; then
  printf ' - %s\n' "${fail_reasons[@]}" >>"$FINAL_TXT"
elif [ "$STABILITY_VERDICT" = "PASS" ]; then
  echo "PASS: critérios de estabilidade satisfeitos" | tee -a "$SUMMARY_TXT" >>"$FINAL_TXT"
fi

exit "$STABILITY_VERDICT_CODE"