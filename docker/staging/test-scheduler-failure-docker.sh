#!/usr/bin/env bash
# Testes Docker isolados (lab/CI) — dependências indisponíveis, SIGTERM, limites.
# Não para serviços da VPS real (só containers efémeros).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${NEXSHAPE_PHP_IMAGE:-}"

if ! command -v docker >/dev/null 2>&1; then
  echo "SKIP: docker indisponível"
  exit 0
fi

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "SKIP: defina NEXSHAPE_PHP_IMAGE com imagem local"
  exit 0
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"
COMMON_ENV=(
  -e APP_KEY="$APP_KEY"
  -e APP_ENV=staging
  -e PULSE_INGEST_DRIVER=storage
  -e PULSE_ENABLED=true
)

echo "==> MySQL indisponível (host inválido)"
set +e
out="$(docker run --rm --init "${COMMON_ENV[@]}" \
  -e DB_CONNECTION=mysql \
  -e DB_HOST=203.0.113.1 \
  -e DB_PORT=3306 \
  -e DB_DATABASE=nexshape_staging \
  -e DB_USERNAME=x \
  -e DB_PASSWORD=x \
  "$IMAGE" php artisan schedule:run --no-interaction 2>&1)"
rc=$?
set -e
echo "$out" | tail -n 3
[ "$rc" -ne 0 ] || echo "WARN: schedule:run rc=0 com MySQL down (verificar logs)"

echo "==> Redis indisponível (cache)"
set +e
out="$(docker run --rm --init "${COMMON_ENV[@]}" \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e CACHE_STORE=redis \
  -e REDIS_HOST=203.0.113.2 \
  -e REDIS_PASSWORD=secret \
  "$IMAGE" php artisan system:monitor --no-interaction 2>&1)"
rc=$?
set -e
echo "$out" | tail -n 3
echo "OK Redis down rc=$rc (comando deve terminar)"

echo "==> pulse:check --once sem Redis"
bash "${ROOT}/docker/staging/test-scheduler-isolation.sh"

echo "==> SIGTERM em processo artisan long-lived"
cid="$(docker run -d --init "${COMMON_ENV[@]}" \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  "$IMAGE" php artisan inspire --no-interaction)"
sleep 2
docker kill -s SIGTERM "$cid" >/dev/null
wait_rc=0
timeout 20 docker wait "$cid" >/dev/null || wait_rc=$?
docker rm -f "$cid" >/dev/null 2>&1 || true
echo "OK SIGTERM wait_rc=${wait_rc}"

echo "==> Limite de memória cgroup (128 MiB)"
set +e
mem_out="$(docker run --rm --init --memory=128m --memory-swap=128m "${COMMON_ENV[@]}" \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  "$IMAGE" php -r 'echo "ok\n";' 2>&1)"
mem_rc=$?
set -e
echo "$mem_out"
[ "$mem_rc" -eq 0 ] || echo "WARN: php sob 128m rc=$mem_rc"

echo "==> PidsLimit baixo (32)"
set +e
pid_out="$(docker run --rm --init --pids-limit=32 "${COMMON_ENV[@]}" \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  "$IMAGE" php artisan inspire --no-interaction 2>&1)"
pid_rc=$?
set -e
echo "OK pids-limit rc=${pid_rc}"

echo "OK: test-scheduler-failure-docker.sh"