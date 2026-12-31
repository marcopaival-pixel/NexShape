#!/usr/bin/env bash
# Coleta /proc como UID www-data (Alpine 82 / Debian 33) — reproduz cenário VPS hidepid.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIX="${ROOT}/docker/staging/fixtures/stability-proc"
COUNT_SH="${ROOT}/docker/staging/stability-count-artisan.sh"
IMAGE="${NEXSHAPE_PHP_IMAGE:-${NEXSHAPE_CI_PHP_IMAGE:-}}"

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  fail "Docker obrigatório para test-scheduler-stability-proc-uid-docker.sh"
fi

bash "${FIX}/build-fixture.sh"

# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

cleanup() {
  local c
  for c in "${_TEST_CID[@]}"; do
    docker rm -f "$c" >/dev/null 2>&1 || true
  done
}
_TEST_CID=()
trap cleanup EXIT

echo "==> UID www-data Alpine (esperado 82)"
cid_alpine="$(docker run -d alpine:3.19 sh -c 'addgroup -g 82 www-data 2>/dev/null || true; adduser -D -u 82 -G www-data www-data 2>/dev/null || true; exec sleep 300')"
_TEST_CID+=("$cid_alpine")
uid="$(stability_container_app_uid "$cid_alpine")"
[ "$uid" = "82" ] || fail "Alpine uid=${uid} (esperado 82)"

echo "==> UID www-data Debian (esperado 33)"
cid_deb="$(docker run -d debian:bookworm-slim sleep 300)"
_TEST_CID+=("$cid_deb")
uid="$(stability_container_app_uid "$cid_deb")"
[ "$uid" = "33" ] || fail "Debian uid=${uid} (esperado 33)"

echo "==> stability_count_artisan com docker exec -u (fixture no container; root falha)"
cid_fixture="$(docker run -d alpine:3.19 sh -c 'addgroup -g 82 www-data 2>/dev/null || true; adduser -D -u 82 -G www-data www-data 2>/dev/null || true; exec sleep 300')"
_TEST_CID+=("$cid_fixture")
tar -C "$FIX" -cf - . | docker exec -i "$cid_fixture" sh -ec 'mkdir -p /tmp/stability-proc && tar -xf - -C /tmp/stability-proc'
docker exec "$cid_fixture" sh -ec 'cd /tmp/stability-proc && sh build-fixture.sh'
docker exec "$cid_fixture" sh -ec 'chown -R 82:82 /tmp/stability-proc && chmod -R u+rwX,go-rwx /tmp/stability-proc/200 /tmp/stability-proc/201 /tmp/stability-proc/400 /tmp/stability-proc/bin'

STABILITY_DOCKER_PROC_ROOT=/tmp/stability-proc
sw="$(stability_count_artisan "$cid_fixture" schedule:work)"
[ "$sw" = "2" ] || fail "lib count schedule:work esperado 2, obteve ${sw}"
pw="$(stability_count_artisan "$cid_fixture" pulse:work)"
[ "$pw" = "1" ] || fail "lib count pulse:work esperado 1, obteve ${pw}"
sr="$(stability_count_artisan "$cid_fixture" schedule:run)"
[ "$sr" = "0" ] || fail "lib count schedule:run esperado 0, obteve ${sr}"

STABILITY_PROC_COUNT_UID=99999
bad_uid="$(stability_count_artisan "$cid_fixture" schedule:work)"
unset STABILITY_PROC_COUNT_UID
unset "_STABILITY_CONTAINER_APP_UID[$cid_fixture]"
[ "$bad_uid" = NA ] || fail "UID inválido deve devolver NA, obteve ${bad_uid}"

unset STABILITY_DOCKER_PROC_ROOT

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  staging_ci_forbid_skip "schedule:work real na imagem NexShape (proc uid)"
  fail "NEXSHAPE_PHP_IMAGE ausente no runner"
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"

echo "==> imagem NexShape: gosu/www-data + schedule:work real"
sched_cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  "$IMAGE" php artisan schedule:work --no-interaction 2>/dev/null || true)"
if [ -z "$sched_cid" ]; then
  fail "não foi possível iniciar schedule:work na imagem ${IMAGE}"
fi
_TEST_CID+=("$sched_cid")
sleep 4
app_uid="$(stability_container_app_uid "$sched_cid")"
[[ "$app_uid" =~ ^[0-9]+$ ]] || fail "uid app inválido: ${app_uid}"
sw="$(stability_count_artisan "$sched_cid" schedule:work)"
[ "$sw" = "1" ] || fail "schedule:work real esperado 1, obteve ${sw} (uid=${app_uid})"
pw="$(stability_count_artisan "$sched_cid" pulse:work)"
[ "$pw" = "0" ] || fail "pulse:work indevido com storage (esperado 0, obteve ${pw})"
echo "OK nexshape schedule:work count=${sw} uid=${app_uid}"

echo "OK: test-scheduler-stability-proc-uid-docker.sh"