#!/usr/bin/env bash
# Regressão do contrato de coleta / validação de amostra (PR #37).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

FIX="${ROOT}/docker/staging/fixtures/stability-sample-vps-pr37.records"
LEGACY_ONELINE='mem=63 cpu=0.11 pids=6 threads=6 schedule_work=1 schedule_run=0 pulse_work=0 pulse_containers=0 queue_heartbeat_ts=1798721117 host_mem=avail_kib=5978756 swap_free_kib=3842596'

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

expect_validate_ok() {
  local driver="$1"
  local records="$2"
  if ! stability_validate_collected_sample "$driver" "$records" >/dev/null 2>&1; then
    fail "esperava OK para driver=${driver}"
  fi
}

expect_validate_fail() {
  local driver="$1"
  local records="$2"
  local needle="${3:-}"
  set +e
  local out
  out="$(stability_validate_collected_sample "$driver" "$records" 2>&1)"
  local rc=$?
  set -e
  [ "$rc" -ne 0 ] || fail "esperava falha de validação"
  if [ -n "$needle" ] && ! printf '%s' "$out" | grep -qF "$needle"; then
    echo "$out" >&2
    fail "diagnóstico deve mencionar: ${needle}"
  fi
}

echo "==> amostra VPS real (fixture PR #37)"
records="$(cat "$FIX")"
expect_validate_ok storage "$records"
display="$(stability_sample_fields_display_line "$records")"
case "$display" in
  *"host_mem=avail_kib=5978756 swap_free_kib=3842596"*) ;;
  *) fail "display line deve preservar host_mem composto: ${display}" ;;
esac
echo OK vps_fixture

echo "==> CPU decimal, inteira e zero"
expect_validate_ok storage "$(printf '%s' "$records" | sed 's/^cpu=.*/cpu=0.11/')"
expect_validate_ok storage "$(printf '%s' "$records" | sed 's/^cpu=.*/cpu=0/')"
expect_validate_ok storage "$(printf '%s' "$records" | sed 's/^cpu=.*/cpu=12/')"
echo OK cpu

echo "==> formato legado linha única rejeitado"
expect_validate_fail storage "$LEGACY_ONELINE" "formato legado"
echo OK legacy_reject

echo "==> campos ausentes / duplicados / sentinelas"
base="$(head -n 9 "$FIX")"
expect_validate_fail storage "${base}" "campo ausente host_mem"
expect_validate_fail storage $'mem=1\ncpu=2' "campo ausente"
dup="$(printf '%s\nmem=9\n' "$records")"
expect_validate_fail storage "$dup" "duplicado"
expect_validate_fail storage "$(sed 's/^mem=.*/mem=NA/' "$FIX")" "mem=NA"
expect_validate_fail storage "$(sed 's/^cpu=.*/cpu=ERR/' "$FIX")" "cpu=ERR"
expect_validate_fail storage "$(sed 's/^queue_heartbeat_ts=.*/queue_heartbeat_ts=STALE/' "$FIX")" "STALE"
expect_validate_fail storage "$(sed 's/^queue_heartbeat_ts=.*/queue_heartbeat_ts=AMBIG/' "$FIX")" "AMBIG"
echo OK negatives

echo "==> host_mem inválido"
expect_validate_fail storage "$(sed 's/^host_mem=.*/host_mem=avail_kib=NA swap_free_kib=0/' "$FIX")" "host_mem"
expect_validate_fail storage "$(sed 's/^host_mem=.*/host_mem=broken/' "$FIX")" "formato inválido"
echo OK host_mem

echo "==> pulse indevido (storage)"
expect_validate_fail storage "$(sed 's/^pulse_work=.*/pulse_work=2/' "$FIX")" "pulse_work=2"
expect_validate_fail storage "$(sed 's/^pulse_containers=.*/pulse_containers=1/' "$FIX")" "pulse_containers=1"
echo OK pulse_storage

echo "==> schedule_work != 1"
expect_validate_fail storage "$(sed 's/^schedule_work=.*/schedule_work=2/' "$FIX")" "schedule_work=2"
echo OK schedule_work

echo "==> OOM delta monotónico"
STABILITY_EVAL_OOM_DELTA=ROTATED
reasons=()
STABILITY_EVAL_PULSE_WORK_MAX=0
STABILITY_EVAL_PULSE_CONTAINERS_MAX=0
STABILITY_EVAL_MEM_SPIKE_SAMPLES=0
STABILITY_EVAL_MEM_SUSTAINED_FAIL=0
STABILITY_EVAL_PIDS_SPIKE_SAMPLES=0
STABILITY_EVAL_PIDS_HARD_MAX=10
STABILITY_EVAL_SCHEDULE_WORK_MIN=1
STABILITY_EVAL_SCHEDULE_WORK_MAX=1
STABILITY_EVAL_SCHEDULE_RUN_PEAK=0
STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES=0
STABILITY_EVAL_UNEXPECTED_RESTARTS=0
STABILITY_EVAL_UNKNOWN_RESTARTS=0
STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES=0
STABILITY_EVAL_EVENT_COLLECTION_ERRORS=0
STABILITY_EVAL_EVIDENCE_COMPLETE=1
STABILITY_EVAL_CONTAINER_REPLACEMENTS=0
STABILITY_EVAL_SCHEDULER_UNHEALTHY=0
STABILITY_EVAL_LIMITS_OK=1
STABILITY_EVAL_NETWORK_OK=1
STABILITY_EVAL_HOMOLOGATION_COMPLETE=1
STABILITY_RUN_DURATION_MIN=60
STABILITY_RUN_INTERVAL_SEC=60
STABILITY_RUN_MODALITY=full
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = INCONCLUSIVE ] || fail "ROTATED deve ser INCONCLUSIVE"
printf '%s\n' "${reasons[@]}" | grep -q "rodado" || fail "motivo rodado"
echo OK oom_rotated

echo "OK: test-scheduler-stability-sample-contract.sh"