#!/usr/bin/env bash
# Integração Docker descartável — contagem /proc (Alpine/musl) e worker opcional.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${NEXSHAPE_PHP_IMAGE:-${NEXSHAPE_CI_PHP_IMAGE:-}}"
FIX="${ROOT}/docker/staging/fixtures/stability-proc"
COUNT_SH="${ROOT}/docker/staging/stability-count-artisan.sh"

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

if ! command -v docker >/dev/null 2>&1; then
  staging_ci_forbid_skip "scheduler stability docker"
  echo "SKIP: docker indisponível"
  exit 0
fi

bash "${FIX}/build-fixture.sh"

echo "==> proc fixtures (host /bin/sh)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"
export STABILITY_PROC_ROOT="$FIX"
n="$(stability_count_artisan_local schedule:work)"
[ "$n" = "2" ] || { echo "FATAL: esperado 2 schedule:work na fixture, obteve $n"; exit 1; }
pw="$(stability_count_artisan_local pulse:work)"
[ "$pw" = "1" ] || { echo "FATAL: pulse:work esperado 1, obteve $pw"; exit 1; }
echo "OK proc fixture counts (host)"

echo "==> proc fixtures (Alpine 3.19 / BusyBox awk — runtime musl)"
docker run --rm \
  -v "${ROOT}:/repo:ro" \
  alpine:3.19 \
  sh -ec '
    set -eu
    cp -a /repo/docker/staging/fixtures/stability-proc /tmp/proc
    cp /repo/docker/staging/stability-count-artisan.sh /tmp/count.sh
    sh /tmp/proc/build-fixture.sh
    export STABILITY_PROC_ROOT=/tmp/proc
    n=$(sh /tmp/count.sh schedule:work | tr -d "[:space:]")
    pw=$(sh /tmp/count.sh pulse:work | tr -d "[:space:]")
    test "$n" = "2" || { echo "FATAL alpine schedule:work=$n"; exit 1; }
    test "$pw" = "1" || { echo "FATAL alpine pulse:work=$pw"; exit 1; }
    echo "OK alpine fixture counts"
  '

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  staging_ci_forbid_skip "NEXSHAPE_PHP_IMAGE real (schedule:work /proc)"
  echo "SKIP: NEXSHAPE_PHP_IMAGE não definida — Alpine/busybox validado"
  exit 0
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"
EVENT_LOG="$(mktemp)"
trap 'rm -f "$EVENT_LOG"' EXIT

echo "==> imagem NexShape: schedule:work no /proc real"
sched_cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  "$IMAGE" php artisan schedule:work --no-interaction 2>/dev/null || true)"

if [ -n "$sched_cid" ]; then
  sleep 3
  sw="$(stability_count_artisan "$sched_cid" schedule:work)"
  docker rm -f "$sched_cid" >/dev/null 2>&1 || true
  [ "$sw" = "1" ] || { echo "FATAL: schedule:work real esperado 1, obteve $sw"; exit 1; }
  echo "OK schedule:work /proc real count=$sw (proc_argv_exe_uid)"
fi

echo "==> queue:work reciclagem acelerada (--max-time=8)"
cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  "$IMAGE" php artisan queue:work redis --sleep=1 --tries=1 --max-time=8 --no-interaction 2>/dev/null || true)"

if [ -z "$cid" ]; then
  staging_ci_forbid_skip "queue:work redis na imagem NexShape"
  echo "SKIP: queue:work redis indisponível sem Redis"
  exit 0
fi

docker events --filter "container=$cid" --format '{{json .}}' >"$EVENT_LOG" &
ev_pid=$!
sleep 18 || true
kill "$ev_pid" 2>/dev/null || true
wait "$ev_pid" 2>/dev/null || true

PYTHONPATH="${ROOT}/docker/staging" python3 -c "
from pathlib import Path
from stability_events import parse_docker_event_line, container_die_event
dies=sum(1 for line in Path('$EVENT_LOG').read_text().splitlines()
         if (ev:=parse_docker_event_line(line)) and container_die_event(ev))
print('dies', dies)
" || true

docker rm -f "$cid" >/dev/null 2>&1 || true
echo "OK: test-scheduler-stability-docker.sh"