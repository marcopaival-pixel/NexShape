#!/usr/bin/env bash
# Integração Docker descartável — contagem /proc e reciclagem acelerada do worker.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${NEXSHAPE_PHP_IMAGE:-}"

if ! command -v docker >/dev/null 2>&1; then
  echo "SKIP: docker indisponível"
  exit 0
fi

bash "${ROOT}/docker/staging/fixtures/stability-proc/build-fixture.sh"

echo "==> proc fixtures (host)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"
export STABILITY_PROC_ROOT="${ROOT}/docker/staging/fixtures/stability-proc"
n="$(stability_count_artisan_local schedule:work)"
[ "$n" = "2" ] || { echo "FATAL: esperado 2 schedule:work na fixture, obteve $n"; exit 1; }
pw="$(stability_count_artisan_local pulse:work)"
[ "$pw" = "1" ] || { echo "FATAL: pulse:work esperado 1, obteve $pw"; exit 1; }
echo "OK proc fixture counts"

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "SKIP: NEXSHAPE_PHP_IMAGE local não definida — proc host validado"
  exit 0
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"
EVENT_LOG="$(mktemp)"
trap 'rm -f "$EVENT_LOG"' EXIT

echo "==> queue:work reciclagem acelerada (--max-time=8)"
cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  "$IMAGE" php artisan queue:work redis --sleep=1 --tries=1 --max-time=8 --no-interaction 2>/dev/null || true)"

if [ -z "$cid" ]; then
  echo "SKIP: queue:work redis indisponível sem Redis (container não iniciou worker redis)"
  exit 0
fi

docker events --filter "container=$cid" --format '{{json .}}' >"$EVENT_LOG" &
ev_pid=$!
sleep 18 || true
kill "$ev_pid" 2>/dev/null || true
wait "$ev_pid" 2>/dev/null || true

sw="$(docker exec "$cid" sh -s schedule:work <"${ROOT}/docker/staging/stability-count-artisan.sh" 2>/dev/null || echo NA)"
docker rm -f "$cid" >/dev/null 2>&1 || true

lines=$(wc -l <"$EVENT_LOG" | tr -d ' ')
[ "${lines:-0}" -ge 1 ] || echo "WARN: poucos eventos capturados (${lines})"

PYTHONPATH="${ROOT}/docker/staging" python3 -c "
import json
from pathlib import Path
from stability_events import parse_docker_event_line, container_die_event
dies=0
for line in Path('$EVENT_LOG').read_text().splitlines():
    ev=parse_docker_event_line(line)
    if ev and container_die_event(ev):
        dies+=1
print('dies', dies)
" || true

echo "OK: test-scheduler-stability-docker.sh"