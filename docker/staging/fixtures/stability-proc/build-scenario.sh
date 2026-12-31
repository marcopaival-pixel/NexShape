#!/usr/bin/env sh
# Cria cenário /proc efémero. Uso: build-scenario.sh <out_dir> <scenario>
set -eu
OUT="${1:?out_dir}"
SCENARIO="${2:?scenario}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

mkdir -p "$OUT"
rm -rf "${OUT:?}/"*
mkdir -p "$OUT/bin"
cp "$ROOT/bin/php" "$OUT/bin/php"
chmod +x "$OUT/bin/php"

_link_php() {
  _id="$1"
  mkdir -p "$OUT/$_id"
  ln -sf "$OUT/bin/php" "$OUT/$_id/exe"
}

case "$SCENARIO" in
  one-work)
    _link_php 200
    printf 'php\n' >"$OUT/200/comm"
    printf 'php\0artisan\0schedule:work\0' >"$OUT/200/cmdline"
    printf 'Threads:\t1\n' >"$OUT/200/status"
    ;;
  two-work)
    for _id in 200 201; do
      _link_php "$_id"
      printf 'php\n' >"$OUT/$_id/comm"
      printf 'php\0artisan\0schedule:work\0' >"$OUT/$_id/cmdline"
      printf 'Threads:\t1\n' >"$OUT/$_id/status"
    done
    ;;
  wrappers-only)
    mkdir -p "$OUT/100"
    printf 'sh\n' >"$OUT/100/comm"
    printf 'docker-init\0/bin/sh\0-c\0php artisan schedule:work\0' >"$OUT/100/cmdline"
    printf 'Threads:\t1\n' >"$OUT/100/status"
    ;;
  abs-paths)
    _link_php 205
    printf 'php\n' >"$OUT/205/comm"
    printf '/usr/local/bin/php\0/var/www/html/artisan\0schedule:work\0' >"$OUT/205/cmdline"
    printf 'Threads:\t1\n' >"$OUT/205/status"
    ;;
  missing-exe)
    mkdir -p "$OUT/200"
    printf 'php\n' >"$OUT/200/comm"
    printf 'php\0artisan\0schedule:work\0' >"$OUT/200/cmdline"
    printf 'Threads:\t1\n' >"$OUT/200/status"
    ;;
  work-plus-heartbeat-no-exe)
    _link_php 200
    printf 'php\n' >"$OUT/200/comm"
    printf 'php\0artisan\0schedule:work\0' >"$OUT/200/cmdline"
    printf 'Threads:\t1\n' >"$OUT/200/status"
    mkdir -p "$OUT/150"
    printf 'php\n' >"$OUT/150/comm"
    printf 'php\0artisan\0nexshape:worker-heartbeat\0scheduler\0' >"$OUT/150/cmdline"
    printf 'Threads:\t1\n' >"$OUT/150/status"
    ;;
  *)
    echo "cenário desconhecido: $SCENARIO" >&2
    exit 1
    ;;
esac