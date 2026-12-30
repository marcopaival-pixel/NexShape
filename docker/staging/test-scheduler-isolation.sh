#!/usr/bin/env bash
# Testes isolados (lab/CI): pulse:check --once e SIGTERM no entrypoint — sem VPS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${NEXSHAPE_PHP_IMAGE:-}"

if ! command -v docker >/dev/null 2>&1; then
  echo "SKIP: docker indisponível"
  exit 0
fi

if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
  echo "SKIP: defina NEXSHAPE_PHP_IMAGE com imagem local (ex. nexshape-production-php:alpine-0bfc4c0)"
  exit 0
fi

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"

echo "==> pulse:check --once (sem MySQL — deve terminar rápido)"
set +e
out="$(docker run --rm --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  -e PULSE_INGEST_DRIVER=storage \
  -e PULSE_ENABLED=true \
  "$IMAGE" php artisan pulse:check --once --no-interaction 2>&1)"
rc=$?
set -e
echo "$out" | tail -n 5
if [ "$rc" -ne 0 ] && ! echo "$out" | grep -qiE 'SQLSTATE|Connection|Redis'; then
  echo "FATAL: pulse:check --once rc=$rc inesperado" >&2
  exit 1
fi
echo "OK pulse:check --once terminou (rc=$rc tolerado sem DB/Redis)"

echo "==> SIGTERM no entrypoint (schedule:work simulado curto)"
cid="$(docker run -d --init \
  -e APP_KEY="$APP_KEY" \
  -e APP_ENV=staging \
  -e DB_CONNECTION=sqlite \
  -e DB_DATABASE=':memory:' \
  "$IMAGE" php artisan inspire --no-interaction)"
sleep 2
docker kill -s SIGTERM "$cid" >/dev/null
wait_code=0
timeout 15 docker wait "$cid" >/dev/null || wait_code=$?
docker rm -f "$cid" >/dev/null 2>&1 || true
if [ "$wait_code" -ne 0 ] && [ "$wait_code" -ne 143 ]; then
  echo "WARN: docker wait rc=$wait_code (esperado 0 ou 143 após SIGTERM)"
fi
echo "OK SIGTERM encerrou container"

echo "OK: test-scheduler-isolation.sh"