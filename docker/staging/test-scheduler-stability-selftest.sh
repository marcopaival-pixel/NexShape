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
expect_rc 2 stability_validate_args 4 60
expect_rc 2 stability_validate_args 60 4
expect_rc 0 stability_validate_args 5 60
expect_rc 0 stability_validate_args 30 60
expect_rc 0 stability_validate_args 60 60
expect_rc 0 stability_validate_args 120 60
[ "$(stability_modality_from_duration 5)" = quick ] || fail "modality 5"
[ "$(stability_modality_from_duration 30)" = intermediate ] || fail "modality 30"
[ "$(stability_modality_from_duration 60)" = full ] || fail "modality 60"
[ "$(stability_min_useful_samples 5 60)" -eq 2 ] || fail "min samples 5min"
[ "$(stability_min_useful_samples 60 60)" -eq 57 ] || fail "min samples 60min"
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

echo "==> proc count fixture (dash/busybox + /proc simulado)"
FIX="${ROOT}/docker/staging/fixtures/stability-proc"
SCEN="${ROOT}/docker/staging/fixtures/stability-proc/build-scenario.sh"
COUNT_SH="${ROOT}/docker/staging/stability-count-artisan.sh"

proc_count() {
  STABILITY_PROC_ROOT="$1" sh "$COUNT_SH" "$2" | tr -d '[:space:]'
}

bash "${FIX}/build-fixture.sh"
export STABILITY_PROC_ROOT="${FIX}"
n="$(proc_count "$FIX" schedule:work)"
[ "$n" = "2" ] || fail "fixture base schedule:work esperado 2, obteve $n"
pw="$(proc_count "$FIX" pulse:work)"
[ "$pw" = "1" ] || fail "pulse:work esperado 1, obteve $pw"
sr="$(proc_count "$FIX" schedule:run)"
[ "$sr" = "0" ] || fail "schedule:run esperado 0 na fixture base, obteve $sr"

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

bash "$SCEN" "$tmpdir/one" one-work
[ "$(proc_count "$tmpdir/one" schedule:work)" = "1" ] || fail "one-work"

bash "$SCEN" "$tmpdir/two" two-work
[ "$(proc_count "$tmpdir/two" schedule:work)" = "2" ] || fail "two-work"

bash "$SCEN" "$tmpdir/wrap" wrappers-only
[ "$(proc_count "$tmpdir/wrap" schedule:work)" = "0" ] || fail "wrappers-only"

bash "$SCEN" "$tmpdir/abs" abs-paths
[ "$(proc_count "$tmpdir/abs" schedule:work)" = "1" ] || fail "abs-paths"

bash "$SCEN" "$tmpdir/none" wrappers-only
[ "$(proc_count "$tmpdir/none" schedule:work)" = "0" ] || fail "none real"

bash "$SCEN" "$tmpdir/miss" missing-exe
set +e
out="$(STABILITY_PROC_ROOT="$tmpdir/miss" sh "$COUNT_SH" schedule:work 2>/dev/null | tr -d '[:space:]')"
miss_rc=$?
set -e
[ "$out" = "ERR" ] || fail "missing-exe esperado ERR, obteve '${out}' (rc=${miss_rc})"

bash "$SCEN" "$tmpdir/noise" work-plus-heartbeat-no-exe
[ "$(proc_count "$tmpdir/noise" schedule:work)" = "1" ] || fail "heartbeat sem exe não deve invalidar schedule:work"

threads=$(STABILITY_PROC_ROOT="$FIX" sh "${ROOT}/docker/staging/stability-thread-count.sh" | tr -d '[:space:]')
[ "$threads" = "7" ] || fail "threads esperado 7, obteve $threads"

# Validar com /bin/sh explicitamente (CI usa dash)
n_dash=$(STABILITY_PROC_ROOT="$FIX" dash "$COUNT_SH" schedule:work | tr -d '[:space:]')
[ "$n_dash" = "2" ] || fail "dash schedule:work esperado 2, obteve $n_dash"
echo "==> redis prefix laravel"
pfx="$(stability_laravel_redis_prefix "${ROOT}/docker/env.staging.example")"
[ -n "$pfx" ] || fail "prefix vazio"
echo "prefix=${pfx}"
echo OK proc

echo "==> proc count method"
[ "$STABILITY_PROCESS_COUNT_METHOD" = proc_argv_exe_uid ] || fail "STABILITY_PROCESS_COUNT_METHOD"
echo OK proc_method

echo "==> normalize_health"
[ "$(stability_normalize_health '')" = unknown ] || fail "empty health"
[ "$(stability_normalize_health healthy)" = healthy ] || fail "healthy"
[ "$(stability_normalize_health HEALTHY)" = healthy ] || fail "healthy upper"
echo OK normalize_health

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
STABILITY_EVAL_HOMOLOGATION_COMPLETE=1
STABILITY_RUN_DURATION_MIN=60
STABILITY_RUN_INTERVAL_SEC=60
STABILITY_RUN_MODALITY=full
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
STABILITY_EVAL_EVIDENCE_COMPLETE=1
STABILITY_EVAL_EVENT_COLLECTION_ERRORS=0
stability_finalize_verdict storage 60 0 0 reasons
[ "$STABILITY_VERDICT" = "FAIL" ] || fail "unexpected fail"

reasons=()
STABILITY_EVAL_UNEXPECTED_RESTARTS=0
STABILITY_EVAL_EVIDENCE_COMPLETE=1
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