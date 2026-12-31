#!/bin/sh
# Conta processos PHP artisan (argv via /proc). Uso: stability-count-artisan.sh <command>
# STABILITY_PROC_ROOT para fixtures de teste (default /proc).
# Saída: contagem ou ERR se /proc não puder ser lido de forma confiável.
set -eu

needle="${1:?command}"
PROC_ROOT="${STABILITY_PROC_ROOT:-/proc}"

if [ ! -d "$PROC_ROOT" ]; then
  printf 'ERR\n'
  exit 1
fi

count=0
errors=0
procs_checked=0

argv0_is_php() {
  case "$1" in
    php) return 0 ;;
    */php) return 0 ;;
    */php[0-9]*) return 0 ;;
    */php[0-9][0-9]*) return 0 ;;
    *) return 1 ;;
  esac
}

for entry in "$PROC_ROOT"/*; do
  case "$entry" in
    "$PROC_ROOT"/[0-9]*) ;;
    *) continue ;;
  esac
  procs_checked=$((procs_checked + 1))

  if [ ! -r "$entry/comm" ] || [ ! -r "$entry/cmdline" ]; then
    errors=$((errors + 1))
    continue
  fi

  comm=$(tr -d '\n' <"$entry/comm" 2>/dev/null) || {
    errors=$((errors + 1))
    continue
  }
  [ "$comm" = "php" ] || continue

  exe_link=$(readlink "$entry/exe" 2>/dev/null) || continue
  case "$exe_link" in *php*) ;; *) continue ;; esac

  matched=0
  art=0
  idx=0
  while IFS= read -r -d '' arg; do
    idx=$((idx + 1))
    if [ "$idx" -eq 1 ]; then
      if ! argv0_is_php "$arg"; then
        break
      fi
    fi
    if [ "$art" -eq 1 ] && [ "$arg" = "$needle" ]; then
      matched=1
      break
    fi
    if [ "$arg" = "artisan" ]; then
      art=1
    else
      art=0
    fi
  done <"$entry/cmdline" 2>/dev/null || {
    errors=$((errors + 1))
    continue
  }

  if [ "$matched" -eq 1 ]; then
    count=$((count + 1))
  fi
done

if [ "$procs_checked" -eq 0 ]; then
  printf 'ERR\n'
  exit 1
fi

if [ "$errors" -gt 0 ]; then
  printf 'ERR\n'
  exit 1
fi

printf '%s\n' "$count"