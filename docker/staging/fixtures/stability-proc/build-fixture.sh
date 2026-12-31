#!/usr/bin/env sh
# Gera cmdline/comm/status e exe → bin/php (sem depender de PHP no host).
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
STUB="${ROOT}/bin/php"

chmod +x "$STUB" 2>/dev/null || true

mkdir -p "$ROOT/100" "$ROOT/200" "$ROOT/201" "$ROOT/400"

printf 'sh\n' >"$ROOT/100/comm"
printf 'docker-init\0/bin/sh\0/usr/local/bin/docker-entrypoint.sh\0php\0artisan\0schedule:work\0' >"$ROOT/100/cmdline"
printf 'Threads:\t1\n' >"$ROOT/100/status"

for id in 200 201; do
  printf 'php\n' >"$ROOT/$id/comm"
done
printf 'php\0artisan\0schedule:work\0' >"$ROOT/200/cmdline"
printf 'php\0artisan\0schedule:work\0' >"$ROOT/201/cmdline"

printf 'php\n' >"$ROOT/400/comm"
printf 'php\0artisan\0pulse:work\0' >"$ROOT/400/cmdline"

for id in 200 201 400; do
  printf 'Threads:\t2\n' >"$ROOT/$id/status"
  ln -sf "$STUB" "$ROOT/$id/exe"
done