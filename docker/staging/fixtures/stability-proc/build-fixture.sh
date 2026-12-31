#!/usr/bin/env sh
# Gera cmdline/comm e symlink exe → php real (CI/VPS). Idempotente.
set -eu
ROOT="$(cd "$(dirname "$0")" && pwd)"
PHP_BIN="${PHP_BIN:-$(command -v php 2>/dev/null || true)}"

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
done

if [ -n "$PHP_BIN" ]; then
  for id in 200 201 400; do
    ln -sf "$PHP_BIN" "$ROOT/$id/exe"
  done
fi