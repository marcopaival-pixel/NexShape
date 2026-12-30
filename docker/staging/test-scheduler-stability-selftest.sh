#!/usr/bin/env bash
# Testes unitários da biblioteca de estabilidade (sem Docker / sem VPS).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

expect_rc() {
  local want="$1"
  shift
  set +e
  "$@"
  local got=$?
  set -e
  [ "$got" -eq "$want" ] || fail "rc esperado ${want}, obteve ${got} em $*"
}

echo "==> validate_args"
expect_rc 2 stability_validate_args 59 60
expect_rc 2 stability_validate_args 60 4
expect_rc 0 stability_validate_args 60 60
expect_rc 0 stability_validate_args 120 60
echo OK validate_args

echo "==> mem spike / sustained"
STABILITY_WARMUP_SAMPLES=2
stability_selftest_eval_mem 300 300 410 395 500
[ "$STABILITY_EVAL_MEM_SPIKE_SAMPLES" -eq 1 ] || fail "spike count ($STABILITY_EVAL_MEM_SPIKE_SAMPLES)"
[ "$STABILITY_EVAL_MEM_SUSTAINED_FAIL" -eq 1 ] || fail "sustained fail"

STABILITY_EVAL_MEM_SPIKE_SAMPLES=0
STABILITY_EVAL_MEM_SUSTAINED_FAIL=0
stability_selftest_eval_mem 300 300 410 390 395
[ "$STABILITY_EVAL_MEM_SPIKE_SAMPLES" -eq 1 ] || fail "tolerated spike"
[ "$STABILITY_EVAL_MEM_SUSTAINED_FAIL" -eq 0 ] || fail "no sustained"
echo OK mem

echo "==> finalize_verdict cenários"
reasons=()
STABILITY_EVAL_MEM_SPIKE_SAMPLES=0
STABILITY_EVAL_MEM_SUSTAINED_FAIL=0
STABILITY_EVAL_PIDS_SPIKE_SAMPLES=0
STABILITY_EVAL_PIDS_HARD_MAX=10
STABILITY_EVAL_SCHEDULE_WORK_MIN=1
STABILITY_EVAL_SCHEDULE_WORK_MAX=1
STABILITY_EVAL_SCHEDULE_RUN_PEAK=1
STABILITY_EVAL_SCHEDULE_RUN_PEAK_SAMPLES=0
STABILITY_EVAL_PULSE_WORK_MAX=0
STABILITY_EVAL_PULSE_CONTAINERS_MAX=0
STABILITY_EVAL_OOM_DELTA=0
STABILITY_EVAL_UNHEALTHY_MAX=0
STABILITY_EVAL_RESTART_DELTA=0
STABILITY_EVAL_CONTAINER_REPLACEMENTS=0
STABILITY_EVAL_SCHEDULER_UNHEALTHY=0
STABILITY_EVAL_LIMITS_OK=1
STABILITY_EVAL_NETWORK_OK=1
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "PASS" ] || fail "expected PASS got $STABILITY_VERDICT"

reasons=()
STABILITY_EVAL_PULSE_WORK_MAX=2
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "FAIL" ] || fail "pulse work fail"

reasons=()
STABILITY_EVAL_PULSE_WORK_MAX=0
STABILITY_EVAL_OOM_DELTA=NA
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "INCONCLUSIVE" ] || fail "oom NA inconclusive"

reasons=()
STABILITY_EVAL_OOM_DELTA=0
stability_finalize_verdict storage 10 0 1 reasons
[ "$STABILITY_VERDICT" = "INTERRUPTED" ] || fail "interrupted"

echo OK finalize_verdict

echo "==> bash -n integração"
bash -n "${ROOT}/docker/staging/test-scheduler-stability.sh"
bash -n "${ROOT}/docker/staging/scheduler-stability-lib.sh"
echo OK syntax

echo "OK: test-scheduler-stability-selftest.sh"