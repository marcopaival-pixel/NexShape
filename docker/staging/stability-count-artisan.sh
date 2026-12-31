#!/bin/sh
# Conta processos PHP artisan (argv via /proc). Uso: stability-count-artisan.sh <command>
# STABILITY_PROC_ROOT para fixtures de teste (default /proc).
# cmdline NUL → linhas com tr (compatível dash, BusyBox sh, Alpine/musl).
# Saída: contagem ou ERR se leitura obrigatória falhar.
set -eu

needle="${STABILITY_ARTISAN_NEEDLE:-${1:-}}"
if [ -z "$needle" ]; then
  printf 'ERR\n'
  exit 1
fi
PROC_ROOT="${STABILITY_PROC_ROOT:-/proc}"

if [ ! -d "$PROC_ROOT" ]; then
  printf 'ERR\n'
  exit 1
fi

argv0_is_php() {
  case "$1" in
    php) return 0 ;;
    */php) return 0 ;;
    */php[0-9]*) return 0 ;;
    */php[0-9][0-9]*) return 0 ;;
  esac
  _b="${1##*/}"
  case "$_b" in
    php|php[0-9]*) return 0 ;;
  esac
  return 1
}

token_is_artisan() {
  case "$1" in
    artisan) return 0 ;;
    */artisan) return 0 ;;
  esac
  [ "${1##*/}" = "artisan" ]
}

stability_exe_is_php() {
  _link=""
  _link="$(readlink "$1" 2>/dev/null)" || return 1
  case "$_link" in
    *php*) return 0 ;;
  esac
  case "${_link##*/}" in
    php|php[0-9]*) return 0 ;;
  esac
  return 1
}

cmdline_matches_needle() {
  _cmdf="$1"
  _needle="$2"
  _idx=0
  _art=0
  _arg=""

  while IFS= read -r _arg || [ -n "$_arg" ]; do
    _idx=$((_idx + 1))
    if [ "$_idx" -eq 1 ]; then
      if ! argv0_is_php "$_arg"; then
        return 1
      fi
    fi
    if [ "$_art" -eq 1 ] && [ "$_arg" = "$_needle" ]; then
      return 0
    fi
    if token_is_artisan "$_arg"; then
      _art=1
    else
      _art=0
    fi
  done <<EOF
$(tr '\0' '\n' <"$_cmdf")
EOF
  return 1
}

count=0
errors=0
procs_checked=0

for entry in "$PROC_ROOT"/*; do
  case "$entry" in
    "$PROC_ROOT"/[0-9]*) ;;
    *) continue ;;
  esac
  procs_checked=$((procs_checked + 1))

  if [ ! -r "$entry/comm" ]; then
    errors=$((errors + 1))
    continue
  fi

  comm=$(tr -d '\n' <"$entry/comm" 2>/dev/null) || {
    errors=$((errors + 1))
    continue
  }

  if [ "$comm" != "php" ]; then
    continue
  fi

  if [ ! -r "$entry/cmdline" ]; then
    errors=$((errors + 1))
    continue
  fi

  if ! cmdline_matches_needle "$entry/cmdline" "$needle"; then
    continue
  fi

  if [ ! -e "$entry/exe" ]; then
    errors=$((errors + 1))
    continue
  fi

  if ! stability_exe_is_php "$entry/exe"; then
    errors=$((errors + 1))
    continue
  fi

  count=$((count + 1))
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