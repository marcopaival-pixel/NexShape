#!/usr/bin/env bash
# Valida classificação de reciclagem queue (--max-time acelerado só em teste).
# Não altera max-time=3600 do staging real.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIX="${ROOT}/docker/staging/fixtures/stability-queue-recycle"
IMAGE="${NEXSHAPE_PHP_IMAGE:-${NEXSHAPE_CI_PHP_IMAGE:-}}"

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

echo "==> queue recycle (fixture + stability_analyze_run.py)"
PYTHONPATH="${ROOT}/docker/staging" python3 -c "
import json, subprocess, sys
from pathlib import Path
root = Path('${ROOT}')
fix = root / 'docker/staging/fixtures/stability-queue-recycle'
rc = subprocess.run([
    sys.executable, str(root / 'docker/staging/stability_analyze_run.py'),
    '--events', str(fix / 'docker-events.jsonl'),
    '--health', str(fix / 'health.jsonl'),
    '--heartbeat', str(fix / 'heartbeat.jsonl'),
    '--queue-inspect', str(fix / 'queue-inspect.json'),
    '--queue-ids', 'cidqueue1234abcd',
    '--queue-started', '0',
    '--restart-delta-queue', '1',
    '--max-recovery', '120',
], capture_output=True, text=True, check=True)
data = json.loads(rc.stdout)
assert data.get('expected_recycles') == 1, data
assert data.get('queue_recycle_status') == 'observed_expected', data
print('OK fixture observed_expected')
"

echo "==> queue recycle not_observed (sem reinício na janela)"
PYTHONPATH="${ROOT}/docker/staging" python3 -c "
import json, subprocess, sys, tempfile
from pathlib import Path
root = Path('${ROOT}')
fix = root / 'docker/staging/fixtures/stability-queue-recycle'
with tempfile.TemporaryDirectory() as td:
    ev = Path(td) / 'ev.jsonl'
    ev.write_text('', encoding='utf-8')
    rc = subprocess.run([
        sys.executable, str(root / 'docker/staging/stability_analyze_run.py'),
        '--events', str(ev),
        '--health', str(fix / 'health.jsonl'),
        '--heartbeat', str(fix / 'heartbeat.jsonl'),
        '--queue-inspect', str(fix / 'queue-inspect.json'),
        '--queue-ids', 'cidqueue1234abcd',
        '--queue-started', '0',
        '--restart-delta-queue', '0',
    ], capture_output=True, text=True, check=True)
    data = json.loads(rc.stdout)
    assert data.get('queue_recycle_status') == 'not_observed', data
    assert data.get('queue_recycle_observed') is False, data
print('OK not_observed')
"

if ! command -v docker >/dev/null 2>&1; then
  staging_ci_forbid_skip "queue recycle docker após fixtures Python"
  echo "SKIP: docker indisponível (fixtures Python OK)"
  exit 0
fi

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  staging_ci_forbid_skip "NEXSHAPE_PHP_IMAGE para reciclagem queue docker"
  echo "SKIP: NEXSHAPE_PHP_IMAGE — reciclagem acelerada em Docker opcional"
  exit 0
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"
EVENT_LOG="$(mktemp)"
trap 'rm -f "$EVENT_LOG"' EXIT

echo "==> queue:work --max-time=8 (descartável; não altera staging)"
cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  "$IMAGE" php artisan queue:work redis --sleep=1 --tries=1 --max-time=8 --no-interaction 2>/dev/null || true)"

if [ -z "$cid" ]; then
  staging_ci_forbid_skip "queue:work com driver redis na imagem NexShape"
  echo "SKIP: queue:work redis sem Redis no CI"
  exit 0
fi

docker events --filter "container=$cid" --format '{{json .}}' >"$EVENT_LOG" &
ev_pid=$!
sleep 20 || true
kill "$ev_pid" 2>/dev/null || true
wait "$ev_pid" 2>/dev/null || true
docker rm -f "$cid" >/dev/null 2>&1 || true

PYTHONPATH="${ROOT}/docker/staging" python3 -c "
from pathlib import Path
from stability_events import parse_docker_event_line, container_die_event
path = Path('${EVENT_LOG}')
dies=sum(1 for line in path.read_text().splitlines()
         if (ev:=parse_docker_event_line(line)) and container_die_event(ev))
assert dies >= 1, f'esperado container die, obteve {dies}'
print('OK docker max-time=8 die event')
"

echo "OK: test-scheduler-stability-queue-recycle-docker.sh"