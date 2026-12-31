#!/bin/sh
# Soma threads reais (/proc/*/status Threads), não confundir com processos.
# STABILITY_PROC_ROOT para fixtures. Saída: número ou ERR.
set -eu

PROC_ROOT="${STABILITY_PROC_ROOT:-/proc}"

if [ ! -d "$PROC_ROOT" ]; then
  printf 'ERR\n'
  exit 1
fi

total=0
errors=0
procs=0

for entry in "$PROC_ROOT"/*; do
  case "$entry" in
    "$PROC_ROOT"/[0-9]*) ;;
    *) continue ;;
  esac
  status="$entry/status"
  [ -r "$status" ] || {
    errors=$((errors + 1))
    continue
  }
  procs=$((procs + 1))
  threads=$(awk '/^Threads:/ {print $2; exit}' "$status" 2>/dev/null) || {
    errors=$((errors + 1))
    continue
  }
  case "$threads" in
    ''|*[!0-9]*) errors=$((errors + 1)); continue ;;
  esac
  total=$((total + threads))
done

if [ "$procs" -eq 0 ]; then
  printf 'ERR\n'
  exit 1
fi

if [ "$errors" -gt 0 ]; then
  printf 'ERR\n'
  exit 1
fi

printf '%s\n' "$total"