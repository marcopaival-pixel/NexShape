#!/usr/bin/env bash
# Simulação determinística das modalidades 5 / 30 / 60 min (veredito sem espera real).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

reset_eval_globals() {
  STABILITY_EVAL_MEM_SPIKE_SAMPLES=0
  STABILITY_EVAL_MEM_SUSTAINED_FAIL=0
  STABILITY_EVAL_PIDS_SPIKE_SAMPLES=0
  STABILITY_EVAL_PIDS_HARD_MAX=10
  STABILITY_EVAL_SCHEDULE_WORK_MIN=1
  STABILITY_EVAL_SCHEDULE_WORK_MAX=1
  STABILITY_EVAL_SCHEDULE_RUN_PEAK=0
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
}

run_modality_pass() {
  local duration="$1"
  local interval="$2"
  stability_validate_args "$duration" "$interval" || fail "args ${duration}/${interval}"
  reset_eval_globals
  local min_samples samples
  min_samples="$(stability_min_useful_samples "$duration" "$interval")"
  samples=$((min_samples + STABILITY_WARMUP_SAMPLES))
  reasons=()
  stability_finalize_verdict storage "$samples" 0 0 reasons
  [ "$STABILITY_VERDICT" = PASS ] || fail "modalidade ${duration}min esperava PASS, obteve ${STABILITY_VERDICT}"
}

run_modality_insufficient() {
  local duration="$1"
  local interval="$2"
  stability_validate_args "$duration" "$interval" || fail "args"
  reset_eval_globals
  reasons=()
  stability_finalize_verdict storage 1 0 0 reasons
  [ "$STABILITY_VERDICT" = INCONCLUSIVE ] || fail "${duration}min poucas amostras"
}

echo "==> modalidades 5 / 30 / 60 min (PASS sintético)"
run_modality_pass 5 60
run_modality_pass 30 60
run_modality_pass 60 60
echo OK pass

echo "==> amostras insuficientes"
run_modality_insufficient 30 60
run_modality_insufficient 60 60
echo OK insufficient

echo "==> reciclagem queue acelerada (analyze_stability)"
PYTHONPATH="${ROOT}/docker/staging" python3 - <<'PY' || fail "queue recycle sim"
from stability_events import analyze_stability

def die_event(cid, exit_code, t):
    return {
        "Type": "container",
        "Action": "die",
        "id": cid,
        "time": t,
        "Actor": {"Attributes": {"exitCode": str(exit_code)}},
    }

def start_event(cid, t):
    return {"Type": "container", "Action": "start", "id": cid, "time": t}

cid = "abc123deadbeef"
events = [die_event(cid, 0, 3600.0), start_event(cid, 3640.0)]
inspect = {
    "HostConfig": {"RestartPolicy": {"Name": "unless-stopped"}},
    "Config": {"Cmd": ["php", "artisan", "queue:work", "redis", "--max-time=3600"]},
}
hb = [
    {"ts": "1970-01-01T00:59:00Z", "queue_ts": "3500"},
    {"ts": "1970-01-01T01:00:45Z", "queue_ts": "3646"},
]
res = analyze_stability(
    events=events,
    queue_container_ids=[cid],
    queue_started_at={cid: 0.0},
    queue_inspect=inspect,
    health_rows=[],
    heartbeat_samples=hb,
    oom_delta=0,
    restart_delta_queue=1,
)
assert res.expected_recycles == 1, res
assert res.unexpected_restarts == 0, res
print("OK recycle expected_recycles=1")
PY
echo OK recycle

echo "OK: test-scheduler-stability-accelerated-modalities.sh"