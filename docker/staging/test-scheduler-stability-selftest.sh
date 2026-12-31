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

echo "==> proc count fixture"
bash "${ROOT}/docker/staging/fixtures/stability-proc/build-fixture.sh"
export STABILITY_PROC_ROOT="${ROOT}/docker/staging/fixtures/stability-proc"
if command -v php >/dev/null 2>&1; then
  n="$(stability_count_artisan_local schedule:work)"
  [ "$n" = "2" ] || fail "schedule:work fixture esperado 2, obteve $n"
  pw="$(stability_count_artisan_local pulse:work)"
  [ "$pw" = "1" ] || fail "pulse:work esperado 1, obteve $pw"
  threads=$(STABILITY_PROC_ROOT="$STABILITY_PROC_ROOT" sh "${ROOT}/docker/staging/stability-thread-count.sh" | tr -d '[:space:]')
  [ "$threads" = "7" ] || fail "threads esperado 7 (sh+3 php), obteve $threads"
else
  echo "SKIP proc exe (php bin ausente no host)"
fi
echo OK proc

echo "==> dedupe fail reasons"
reasons=("a" "b" "a")
stability_dedupe_reasons reasons
[ "${#reasons[@]}" -eq 2 ] || fail "dedupe"
echo OK dedupe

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
STABILITY_EVAL_UNEXPECTED_RESTARTS=0
STABILITY_EVAL_UNKNOWN_RESTARTS=0
STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES=0
STABILITY_EVAL_EVENT_COLLECTION_ERRORS=0
STABILITY_EVAL_EVIDENCE_COMPLETE=1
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
STABILITY_EVAL_UNEXPECTED_RESTARTS=0
STABILITY_EVAL_UNKNOWN_RESTARTS=0
STABILITY_EVAL_EVIDENCE_COMPLETE=1
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "INCONCLUSIVE" ] || fail "oom NA inconclusive"

reasons=()
STABILITY_EVAL_OOM_DELTA=0
STABILITY_EVAL_UNKNOWN_RESTARTS=1
STABILITY_EVAL_EVIDENCE_COMPLETE=0
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "INCONCLUSIVE" ] || fail "unknown restart inconclusive"

reasons=()
STABILITY_EVAL_UNKNOWN_RESTARTS=0
STABILITY_EVAL_UNEXPECTED_RESTARTS=2
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "FAIL" ] || fail "unexpected fail"

reasons=()
STABILITY_EVAL_UNEXPECTED_RESTARTS=0
STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES=1
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "FAIL" ] || fail "persistent health"

reasons=()
STABILITY_EVAL_PERSISTENT_HEALTH_FAILURES=0
stability_finalize_verdict storage 10 0 1 reasons
[ "$STABILITY_VERDICT" = "INTERRUPTED" ] || fail "interrupted"

echo OK finalize_verdict

echo "==> python events selftest"
PYTHONPATH="${ROOT}/docker/staging" python3 "${ROOT}/docker/staging/test-stability-events-selftest.py"
echo OK events

echo "==> bash -n integração"
bash -n "${ROOT}/docker/staging/test-scheduler-stability.sh"
bash -n "${ROOT}/docker/staging/scheduler-stability-lib.sh"
echo OK syntax

echo "OK: test-scheduler-stability-selftest.sh"