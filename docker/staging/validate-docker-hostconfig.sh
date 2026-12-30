#!/usr/bin/env bash
# Valida HostConfig do container (limites efectivos no Docker Engine).
# Uso: validate-docker-hostconfig.sh <container_id_or_name> [max_pids] [max_mem_mib]
set -euo pipefail

TARGET="${1:?container}"
MAX_PIDS="${2:-64}"
MAX_MEM_MIB="${3:-512}"

json="$(docker inspect "$TARGET" --format '{{json .HostConfig}}')"
mem="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(h.get('Memory',0))")"
mem_res="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(h.get('MemoryReservation',0))")"
nano="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(h.get('NanoCpus',0))")"
pids="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(h.get('PidsLimit',0))")"
swap="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(h.get('MemorySwap',-1))")"
init="$(printf '%s' "$json" | python3 -c "import json,sys; h=json.load(sys.stdin); print(1 if h.get('Init') else 0)")"

mem_mib=$((mem / 1024 / 1024))
max_bytes=$((MAX_MEM_MIB * 1024 * 1024))

fail=0
if [ "$mem" -eq 0 ]; then
  echo "WARN: Memory=0 (limite não aplicado ou sem cgroup)"
  fail=1
elif [ "$mem" -gt "$max_bytes" ]; then
  echo "FATAL: Memory ${mem_mib}MiB > esperado ${MAX_MEM_MIB}MiB"
  fail=1
fi
if [ "$pids" -gt 0 ] && [ "$pids" -gt "$MAX_PIDS" ]; then
  echo "FATAL: PidsLimit ${pids} > ${MAX_PIDS}"
  fail=1
fi

echo "OK HostConfig ${TARGET}: Memory=${mem_mib}MiB Reservation=$((mem_res/1024/1024))MiB NanoCpus=${nano} PidsLimit=${pids} MemorySwap=${swap} Init=${init}"
exit "$fail"