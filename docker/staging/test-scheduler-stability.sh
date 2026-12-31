#!/usr/bin/env bash
# Teste de estabilidade do scheduler (VPS/lab).
# Uso: test-scheduler-stability.sh [--preflight-only] [duracao_min=60] [intervalo_seg=60]
# Modalidades: 5–29 min rápido | 30–59 intermediário | >=60 completo (homologação; padrão 60).
# Exit: 0 PASS | 1 FAIL | 2 INTERRUPTED | 3 INCONCLUSIVE
# Não faz deploy, prune nem altera volumes.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PREFLIGHT_ONLY=0
DURATION_MIN=60
INTERVAL_SEC=60
while [ $# -gt 0 ]; do
  case "$1" in
    --preflight-only)
      PREFLIGHT_ONLY=1
      shift
      ;;
    --help|-h)
      echo "Uso: test-scheduler-stability.sh [--preflight-only] [duracao_min=60] [intervalo_seg=60]"
      exit 0
      ;;
    *)
      if [ "$DURATION_MIN" = 60 ] && [[ "$1" =~ ^[0-9]+$ ]]; then
        DURATION_MIN="$1"
        shift
        if [ $# -gt 0 ] && [[ "$1" =~ ^[0-9]+$ ]]; then
          INTERVAL_SEC="$1"
          shift
        fi
      else
        echo "ERRO: argumento desconhecido: $1" >&2
        exit 2
      fi
      ;;
  esac
done

# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${REPO_ROOT}/docker/staging/scheduler-stability-lib.sh"
if [ "$PREFLIGHT_ONLY" -eq 1 ]; then
  MODALITY=preflight
  MODALITY_LABEL="pre-voo (sem cronometro prolongado)"
  HOMOLOGATION_COMPLETE=0
else
  stability_validate_args "$DURATION_MIN" "$INTERVAL_SEC"
  MODALITY="$STABILITY_RUN_MODALITY"
  MODALITY_LABEL="$(stability_modality_label_pt "$DURATION_MIN")"
  HOMOLOGATION_COMPLETE=0
  if [ "$MODALITY" = full ] && [ "$DURATION_MIN" -ge "$STABILITY_FULL_HOMOLOGATION_MIN_MIN" ]; then
    HOMOLOGATION_COMPLETE=1
  fi
fi

ENV_FILE="${NEXSHAPE_STAGING_ENV_FILE:-${REPO_ROOT}/docker/.env.staging}"
STAGING_COMPOSE_PROJECT_NAME="${STAGING_COMPOSE_PROJECT_NAME:-${NEXSHAPE_STAGING_PROJECT:-nexshape-staging-1}}"
PROJECT="$STAGING_COMPOSE_PROJECT_NAME"
export COMPOSE_PROJECT_NAME="$PROJECT"
OUT_DIR="${NEXSHAPE_STABILITY_EVIDENCE:-${REPO_ROOT}/NEXSHAPE_STABILITY_EVIDENCE}"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="${OUT_DIR}/scheduler-stability-${STAMP}"
REPORT="${RUN_DIR}/samples.tsv"
HEALTH_JSONL="${RUN_DIR}/health.jsonl"
HEARTBEAT_JSONL="${RUN_DIR}/heartbeat.jsonl"
EVENTS_JSONL="${RUN_DIR}/docker-events.jsonl"
SUMMARY_TXT="${RUN_DIR}/summary.txt"
SUMMARY_JSON="${RUN_DIR}/summary.json"
FINAL_TXT="${RUN_DIR}/report.txt"
HOSTCONFIG_JSON="${RUN_DIR}/scheduler-hostconfig.json"
QUEUE_INSPECT_JSON="${RUN_DIR}/queue-inspect-start.json"
RESTART_ANALYSIS_JSON="${RUN_DIR}/restart-analysis.json"
META_JSON="${RUN_DIR}/meta.json"

# shellcheck source=docker/staging/staging-compose-lib.sh
. "${REPO_ROOT}/docker/staging/staging-compose-lib.sh"
export STAGING_REPO_ROOT="$REPO_ROOT"
# shellcheck source=docker/staging/staging-guards.sh
. "${REPO_ROOT}/docker/staging/staging-guards.sh"
PROJECT_NAME="$PROJECT"
STAGING_COMPOSE_PROJECT_NAME="$PROJECT"
staging_admin_entry_init
STAGING_COMPOSE_PROJECT_NAME="$PROJECT"
PROJECT_NAME="$PROJECT"
export ENV_FILE
staging_admin_build_compose_cmd
cd "$REPO_ROOT"
COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )

if [ ! -f "$ENV_FILE" ]; then
  echo "ERRO: ${ENV_FILE} ausente" >&2
  exit 1
fi

mkdir -p "$RUN_DIR"
: >"$SUMMARY_TXT"
: >"$HEALTH_JSONL"
: >"$HEARTBEAT_JSONL"

PULSE_DRIVER="$(grep -E '^PULSE_INGEST_DRIVER=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '\"' || true)"
PULSE_DRIVER="${PULSE_DRIVER:-storage}"
PULSE_DRIVER="${PULSE_DRIVER,,}"
REDIS_PASSWORD="$(grep -E '^REDIS_PASSWORD=' "$ENV_FILE" | tail -1 | cut -d= -f2- | tr -d '\"' || true)"

INTERRUPTED=0
EVENT_MONITOR_PID=""
trap 'INTERRUPTED=1; stability_event_monitor_stop "$EVENT_MONITOR_PID"; echo "INTERRUPTED em $(date -u +%Y-%m-%dT%H:%M:%SZ)" >>"$SUMMARY_TXT"' INT TERM

started_epoch="$(date +%s)"
initial_oom="$(stability_oom_baseline_count)"
samples=0
valid_samples=0
collection_errors=0
event_collection_errors=0
fail_reasons=()

declare -A INITIAL_CIDS=()
declare -A INITIAL_RESTARTS=()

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
eval_queue_restart_delta=0
eval_expected_recycles=0
eval_unexpected_restarts=0
eval_unknown_restarts=0
eval_transient_health=0
eval_persistent_health=0
eval_queue_recovery_sec=""
eval_queue_hb_gap_sec=""
eval_evidence_complete=1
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

echo -e "ts\tscheduler_cid\tscheduler_mem_mib\tscheduler_cpu_pct\tscheduler_pids\tscheduler_threads\tschedule_work\tschedule_run\tpulse_work\tpulse_containers\tunhealthy_services\tcollection_error\tcollection_fields_failed\tqueue_heartbeat_ts\thost_mem\trc_delta\toom_delta" >"$REPORT"

{
  if [ "$PREFLIGHT_ONLY" -eq 1 ]; then
    echo "Pre-voo coleta (monitoramento prolongado nao iniciado) → ${RUN_DIR}"
    echo "modalidade=preflight (${MODALITY_LABEL})"
    echo "homologacao_completa_equiv=0"
    echo "monitoramento_prolongado=nao_iniciado"
  else
    echo "Coleta ${DURATION_MIN} min / ${INTERVAL_SEC}s → ${RUN_DIR}"
    echo "modalidade=${MODALITY} (${MODALITY_LABEL})"
    echo "homologacao_completa_equiv=${HOMOLOGATION_COMPLETE}"
  fi
  echo "Compose project: ${PROJECT}"
  echo "PULSE_INGEST_DRIVER=${PULSE_DRIVER}"
  echo "process_count_method=${STABILITY_PROCESS_COUNT_METHOD}"
  echo "proc_count_user=${STABILITY_PROC_COUNT_USER}"
  echo "oom_baseline=${initial_oom}"
} | tee -a "$SUMMARY_TXT"

record_service_baseline

if ! stability_run_preflight COMPOSE "$PROJECT" "$ENV_FILE" "$REDIS_PASSWORD" "$PULSE_DRIVER" | tee -a "$SUMMARY_TXT"; then
  {
    echo "verdict=PREFLIGHT_FAIL"
    echo "exit_code=${STABILITY_STATUS_FAIL}"
    echo "preflight_only=${PREFLIGHT_ONLY}"
  } | tee -a "$SUMMARY_TXT" "$FINAL_TXT"
  exit "$STABILITY_STATUS_FAIL"
fi

if [ "$PREFLIGHT_ONLY" -eq 1 ]; then
  {
    echo "verdict=PREFLIGHT_OK"
    echo "exit_code=${STABILITY_STATUS_PASS}"
    echo "preflight_only=1"
  } | tee "$FINAL_TXT" >>"$SUMMARY_TXT"
  exit "$STABILITY_STATUS_PASS"
fi

EVENT_MONITOR_PID="$(stability_event_monitor_start "$PROJECT" "$EVENTS_JSONL")"

queue_cid_start="${INITIAL_CIDS[queue]:-}"
if [ -n "$queue_cid_start" ]; then
  stability_inspect_json "$queue_cid_start" >"$QUEUE_INSPECT_JSON" 2>/dev/null || {
    event_collection_errors=$((event_collection_errors + 1))
    eval_evidence_complete=0
  }
else
  event_collection_errors=$((event_collection_errors + 1))
  eval_evidence_complete=0
fi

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

redis_cid="$(stability_compose_service_id COMPOSE redis)"
queue_started_start=0
if [ -n "$queue_cid_start" ]; then
  queue_started_start="$(stability_container_started_epoch "$queue_cid_start")"
fi

end_epoch=$(( $(date +%s) + DURATION_MIN * 60 ))

collect_sample() {
  local ts cid mem cpu pids threads sw sr pw pulse_n unhealthy host_mem oom_d coll_err coll_fields sched_health q_hb
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  coll_err=0

  cid="$(stability_compose_service_id COMPOSE scheduler)"
  if [ -z "$cid" ]; then
    fail_reasons+=("scheduler container ausente em ${ts}")
    coll_err=1
    echo -e "${ts}\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\tNA\t1\tscheduler_absent\tNA\tNA\t0\tNA" >>"$REPORT"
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
  q_hb="$(stability_queue_heartbeat_ts "$redis_cid" "$REDIS_PASSWORD" "$ENV_FILE")"
  if [ "$q_hb" = NA ] || [ "$q_hb" = AMBIG ] || [ "$q_hb" = STALE ]; then
    coll_err=1
  fi

  coll_fields="$(stability_collection_error_fields "$mem" "$cpu" "$pids" "$threads" "$sw" "$sr" "$pw")"
  for v in mem cpu pids threads sw sr pw; do
    if [ "${!v}" = NA ]; then
      coll_err=1
    fi
  done

  unhealthy=0
  sched_health="healthy"
  local -A svc_health=()
  local health_rows=""
  if ! health_rows="$(stability_service_health_rows COMPOSE 2>>"$SUMMARY_TXT")"; then
    coll_err=1
    health_rows=""
  fi
  while IFS=$'\t' read -r svc h st; do
    [ -z "${svc:-}" ] && continue
    norm="$(stability_normalize_health "$h")"
    svc_health[$svc]="$norm"
    case "$norm" in
      healthy|no-healthcheck) ;;
      *)
        unhealthy=$((unhealthy + 1))
        [ "$svc" = scheduler ] && sched_health="$norm"
        ;;
    esac
  done <<< "$health_rows"

  health_args=()
  for k in "${!svc_health[@]}"; do
    health_args+=("${k}=${svc_health[$k]}")
  done
  python3 -c "import json,sys
ts, path = sys.argv[1], sys.argv[2]
services = {}
for part in sys.argv[3:]:
    if '=' in part:
        k, v = part.split('=', 1)
        services[k] = v
with open(path, 'a', encoding='utf-8') as f:
    f.write(json.dumps({'ts': ts, 'services': services}) + '\n')
" "$ts" "$HEALTH_JSONL" "${health_args[@]}" 2>/dev/null || coll_err=1

  printf '{"ts":"%s","queue_ts":"%s"}\n' "$ts" "$q_hb" >>"$HEARTBEAT_JSONL"

  oom_d="$(stability_oom_delta "$initial_oom")"

  echo -e "${ts}\t${cid}\t${mem}\t${cpu}\t${pids}\t${threads}\t${sw}\t${sr}\t${pw}\t${pulse_n}\t${unhealthy}\t${coll_err}\t${coll_fields}\t${q_hb}\t${host_mem}\t0\t${oom_d}" >>"$REPORT"

  if [ "$coll_err" -eq 1 ]; then
    collection_errors=$((collection_errors + 1))
    echo "coleta_falha ts=${ts} fields=${coll_fields}" >>"$SUMMARY_TXT"
  else
    valid_samples=$((valid_samples + 1))
  fi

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

stability_event_monitor_stop "$EVENT_MONITOR_PID"
EVENT_MONITOR_PID=""

finished_epoch="$(date +%s)"
effective_duration_sec=$((finished_epoch - started_epoch))

for svc in "${STABILITY_REQUIRED_SERVICES[@]}"; do
  local_cid="$(stability_compose_service_id COMPOSE "$svc")"
  [ -z "$local_cid" ] && continue
  rest_now="$(stability_restart_count "$local_cid")"
  rest_base="${INITIAL_RESTARTS[$svc]:-0}"
  if [[ "$rest_now" =~ ^[0-9]+$ ]] && [[ "$rest_base" =~ ^[0-9]+$ ]]; then
    if [ "$rest_now" -gt "$rest_base" ]; then
      delta=$((rest_now - rest_base))
      eval_restart_delta=$((eval_restart_delta + delta))
      if [ "$svc" = queue ]; then
        eval_queue_restart_delta=$delta
      fi
    fi
  fi
  if [ -n "${INITIAL_CIDS[$svc]:-}" ] && [ "$local_cid" != "${INITIAL_CIDS[$svc]}" ]; then
    container_replacements=$((container_replacements + 1))
  fi
done

final_oom_d="$(stability_oom_delta "$initial_oom")"

if [ ! -s "$EVENTS_JSONL" ] && [ "$eval_queue_restart_delta" -gt 0 ]; then
  event_collection_errors=$((event_collection_errors + 1))
  eval_evidence_complete=0
fi

analysis_json="$(PYTHONPATH="${REPO_ROOT}/docker/staging" python3 "${REPO_ROOT}/docker/staging/stability_analyze_run.py" \
  --events "$EVENTS_JSONL" \
  --health "$HEALTH_JSONL" \
  --heartbeat "$HEARTBEAT_JSONL" \
  --queue-inspect "$QUEUE_INSPECT_JSON" \
  --queue-ids "${INITIAL_CIDS[queue]:-}" \
  --queue-started "$queue_started_start" \
  --oom-delta "${final_oom_d}" \
  --restart-delta-queue "$eval_queue_restart_delta" \
  --max-recovery "$STABILITY_QUEUE_RECOVERY_MAX_SEC" 2>>"$SUMMARY_TXT")" || {
  event_collection_errors=$((event_collection_errors + 1))
  eval_evidence_complete=0
  analysis_json='{}'
}

printf '%s\n' "$analysis_json" >"$RESTART_ANALYSIS_JSON"

eval_expected_recycles="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("expected_recycles",0))' 2>/dev/null || echo 0)"
eval_unexpected_restarts="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("unexpected_restarts",0))' 2>/dev/null || echo 0)"
eval_unknown_restarts="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("unknown_restarts",0))' 2>/dev/null || echo 0)"
eval_transient_health="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("transient_health_events",0))' 2>/dev/null || echo 0)"
eval_persistent_health="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("persistent_health_failures",0))' 2>/dev/null || echo 0)"
eval_queue_recovery_sec="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; d=json.load(sys.stdin); v=d.get("queue_recovery_seconds"); print("" if v is None else v)' 2>/dev/null || echo "")"
eval_queue_hb_gap_sec="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; d=json.load(sys.stdin); v=d.get("queue_heartbeat_gap_seconds"); print("" if v is None else v)' 2>/dev/null || echo "")"
if printf '%s' "$analysis_json" | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if d.get("evidence_complete",True) else 1)' 2>/dev/null; then
  :
else
  eval_evidence_complete=0
fi

# Reinícios não fila: contam como inesperados
for svc in "${STABILITY_REQUIRED_SERVICES[@]}"; do
  [ "$svc" = queue ] && continue
  local_cid="$(stability_compose_service_id COMPOSE "$svc")"
  [ -z "$local_cid" ] && continue
  rest_now="$(stability_restart_count "$local_cid")"
  rest_base="${INITIAL_RESTARTS[$svc]:-0}"
  if [[ "$rest_now" =~ ^[0-9]+$ ]] && [[ "$rest_base" =~ ^[0-9]+$ ]]; then
    if [ "$rest_now" -gt "$rest_base" ]; then
      eval_unexpected_restarts=$((eval_unexpected_restarts + rest_now - rest_base))
    fi
  fi
done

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
STABILITY_EVAL_EXPECTED_RECYCLES=$eval_expected_recycles
STABILITY_EVAL_UNEXPECTED_RESTARTS=$eval_unexpected_restarts
STABILITY_EVAL_UNKNOWN_RESTARTS=$eval_unknown_restarts
STABILITY_EVAL_TRANSIENT_HEALTH_EVENTS=$eval_transient_health
STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES=$eval_persistent_health
STABILITY_EVAL_EVENT_COLLECTION_ERRORS=$event_collection_errors
STABILITY_EVAL_EVIDENCE_COMPLETE=$eval_evidence_complete
STABILITY_EVAL_HOMOLOGATION_COMPLETE=$HOMOLOGATION_COMPLETE

eval_queue_recycle_observed="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(1 if json.load(sys.stdin).get("queue_recycle_observed") else 0)' 2>/dev/null || echo 0)"
eval_queue_recycle_status="$(printf '%s' "$analysis_json" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("queue_recycle_status","not_observed"))' 2>/dev/null || echo not_observed)"

stability_finalize_verdict "$PULSE_DRIVER" "$samples" "$collection_errors" "$INTERRUPTED" fail_reasons
stability_dedupe_reasons fail_reasons

FAIL_REASONS_JSON="$(printf '%s\n' "${fail_reasons[@]}" | python3 -c 'import json,sys; print(json.dumps([l.strip() for l in sys.stdin if l.strip()]))')"
export STABILITY_VERDICT STABILITY_VERDICT_CODE FAIL_REASONS_JSON

python3 -c "import json, os
meta = {
    'started_epoch': int('${started_epoch}'),
    'finished_epoch': int('${finished_epoch}'),
    'effective_duration_sec': int('${effective_duration_sec}'),
    'duration_min_requested': int('${DURATION_MIN}'),
    'interval_sec': int('${INTERVAL_SEC}'),
    'modality': '${MODALITY}',
    'modality_label': '${MODALITY_LABEL}',
    'homologation_complete_equivalent': bool(int('${HOMOLOGATION_COMPLETE}')),
    'valid_samples': int('${valid_samples}'),
    'samples': int('${samples}'),
    'process_count_method': '${STABILITY_PROCESS_COUNT_METHOD}',
    'queue_recovery_max_sec': int('${STABILITY_QUEUE_RECOVERY_MAX_SEC}'),
}
with open('${META_JSON}', 'w', encoding='utf-8') as f:
    json.dump(meta, f, indent=2)
qrec = '${eval_queue_recovery_sec}'
qhb = '${eval_queue_hb_gap_sec}'
restart = json.load(open('${RESTART_ANALYSIS_JSON}', encoding='utf-8'))
summary = {
    'verdict': os.environ['STABILITY_VERDICT'],
    'exit_code': int(os.environ['STABILITY_VERDICT_CODE']),
    'duration_min_requested': int('${DURATION_MIN}'),
    'interval_sec': int('${INTERVAL_SEC}'),
    'modality': '${MODALITY}',
    'modality_label': '${MODALITY_LABEL}',
    'homologation_complete_equivalent': bool(int('${HOMOLOGATION_COMPLETE}')),
    'samples': int('${samples}'),
    'valid_samples': int('${valid_samples}'),
    'effective_duration_sec': int('${effective_duration_sec}'),
    'queue_recycle_observed': bool(int('${eval_queue_recycle_observed}')),
    'queue_recycle_status': '${eval_queue_recycle_status}',
    'collection_errors': int('${collection_errors}'),
    'event_collection_errors': int('${event_collection_errors}'),
    'process_count_method': '${STABILITY_PROCESS_COUNT_METHOD}',
    'pulse_ingest_driver': '${PULSE_DRIVER}',
    'container_replacements': int('${container_replacements}'),
    'expected_recycles': int('${eval_expected_recycles}'),
    'unexpected_restarts': int('${eval_unexpected_restarts}'),
    'unknown_restarts': int('${eval_unknown_restarts}'),
    'queue_recovery_seconds': float(qrec) if qrec else None,
    'queue_heartbeat_gap_seconds': float(qhb) if qhb else None,
    'transient_health_events': int('${eval_transient_health}'),
    'persistent_health_failures': int('${eval_persistent_health}'),
    'metrics': {
        'schedule_work_min': int('${eval_schedule_work_min}'),
        'schedule_work_max': int('${eval_schedule_work_max}'),
        'schedule_run_peak': int('${eval_schedule_run_peak}'),
        'pulse_work_max': int('${eval_pulse_work_max}'),
        'scheduler_pids_max': int('${eval_pids_hard_max}'),
        'oom_delta': '${final_oom_d}',
        'restart_delta': int('${eval_restart_delta}'),
        'unhealthy_services_max': int('${eval_unhealthy_max}'),
    },
    'fail_reasons': json.loads(os.environ['FAIL_REASONS_JSON']),
    'restart_analysis': restart,
}
with open('${SUMMARY_JSON}', 'w', encoding='utf-8') as f:
    json.dump(summary, f, indent=2)
"

{
  echo "verdict=${STABILITY_VERDICT}"
  echo "exit_code=${STABILITY_VERDICT_CODE}"
  echo "samples=${samples}"
  echo "valid_samples=${valid_samples}"
  echo "effective_duration_sec=${effective_duration_sec}"
  echo "collection_errors=${collection_errors}"
  echo "event_collection_errors=${event_collection_errors}"
  echo "process_count_method=${STABILITY_PROCESS_COUNT_METHOD}"
  echo "schedule_work_min=${eval_schedule_work_min}"
  echo "schedule_work_max=${eval_schedule_work_max}"
  echo "schedule_run_peak=${eval_schedule_run_peak}"
  echo "pulse_work_max=${eval_pulse_work_max}"
  echo "pids_hard_max=${eval_pids_hard_max}"
  echo "oom_delta=${final_oom_d}"
  echo "restart_delta=${eval_restart_delta}"
  echo "expected_recycles=${eval_expected_recycles}"
  echo "unexpected_restarts=${eval_unexpected_restarts}"
  echo "unknown_restarts=${eval_unknown_restarts}"
  echo "queue_recovery_seconds=${eval_queue_recovery_sec:-NA}"
  echo "queue_heartbeat_gap_seconds=${eval_queue_hb_gap_sec:-NA}"
  echo "transient_health_events=${eval_transient_health}"
  echo "persistent_health_failures=${eval_persistent_health}"
  echo "container_replacements=${container_replacements}"
} >>"$SUMMARY_TXT"

{
  echo "=== Relatório estabilidade scheduler ==="
  echo "Veredito: ${STABILITY_VERDICT} (exit ${STABILITY_VERDICT_CODE})"
  echo "Modalidade: ${MODALITY} (${MODALITY_LABEL})"
  echo "Duração pedida: ${DURATION_MIN} min (efectiva ${effective_duration_sec}s)"
  echo "Homologação completa (>=${STABILITY_FULL_HOMOLOGATION_MIN_MIN} min): ${HOMOLOGATION_COMPLETE}"
  echo "Reciclagem queue: ${eval_queue_recycle_status} (observada=${eval_queue_recycle_observed})"
  echo "Diretório: ${RUN_DIR}"
  echo "Amostras: ${samples} (válidas ${valid_samples}, warm-up ${STABILITY_WARMUP_SAMPLES})"
  echo "Pulse driver: ${PULSE_DRIVER}"
  echo "Método contagem processos: ${STABILITY_PROCESS_COUNT_METHOD}"
  echo "Reciclagens queue esperadas: ${eval_expected_recycles}"
  echo "Reinícios inesperados: ${eval_unexpected_restarts}"
  echo "Reinícios não classificados: ${eval_unknown_restarts}"
  if [ "${#fail_reasons[@]}" -gt 0 ]; then
    echo "Motivos:"
    printf ' - %s\n' "${fail_reasons[@]}"
  elif [ "$STABILITY_VERDICT" = "PASS" ]; then
    echo "PASS: critérios de estabilidade satisfeitos"
  fi
  if [ "$HOMOLOGATION_COMPLETE" -eq 0 ]; then
    echo "NOTA: este run (${MODALITY}, ${DURATION_MIN} min) não substitui homologação completa (>=${STABILITY_FULL_HOMOLOGATION_MIN_MIN} min)."
  fi
} | tee "$FINAL_TXT" >>"$SUMMARY_TXT"

exit "$STABILITY_VERDICT_CODE"