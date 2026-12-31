#!/usr/bin/env bash
# Cenários negativos da scheduler-stability-lib (sem VPS; Docker opcional para Redis).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT

echo "==> normalize_health"
[ "$(stability_normalize_health healthy)" = healthy ] || fail "healthy"
[ "$(stability_normalize_health '')" = unknown ] || fail "empty must be unknown"
[ "$(stability_normalize_health unhealthy)" = unhealthy ] || fail "unhealthy"
[ "$(stability_normalize_health no-healthcheck)" = no-healthcheck ] || fail "no-healthcheck"
echo OK normalize_health

echo "==> compose lookup (mock compose, sem referência circular)"
mock_compose="${tmpdir}/mock-compose.sh"
cat >"$mock_compose" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
mode="${MOCK_COMPOSE_MODE:-ok}"
[ "${1:-}" = ps ] || { echo "unexpected mock argv: $*" >&2; exit 2; }
shift
if [ "${1:-}" = -q ]; then
  svc="${2:-}"
  case "$mode" in
    ok)
      case "$svc" in
        missing) ;;
        multi)
          printf '%s\n' "abcd1234ef567890abcd1234ef567890abcd1234ef567890abcd1234ef56"
          printf '%s\n' "bbbb1234ef567890abcd1234ef567890abcd1234ef567890abcd1234ef56"
          ;;
        *) printf '%s\n' "abcd1234ef567890abcd1234ef567890abcd1234ef567890abcd1234ef56" ;;
      esac
      ;;
    fail) echo "compose boom" >&2; exit 1 ;;
    timeout) exit 124 ;;
    permission) echo "permission denied" >&2; exit 1 ;;
    invalid) printf 'not-a-cid\n' ;;
    *) echo "unknown mode ${mode}" >&2; exit 2 ;;
  esac
  exit 0
fi
if [ "${1:-}" = --format ]; then
  case "$mode" in
    health)
      printf 'scheduler\t\trunning\n'
      printf 'queue\thealthy\trunning\n'
      ;;
    health_fail) echo "ps health fail" >&2; exit 1 ;;
    health_empty) ;;
    *) printf 'queue\thealthy\trunning\n' ;;
  esac
  exit 0
fi
echo "unexpected ps invocation: $*" >&2
exit 2
MOCK
chmod +x "$mock_compose"

export MOCK_COMPOSE_MODE=ok
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE scheduler)"
[ "${lookup%%$'\t'*}" = ok ] || fail "scheduler lookup ${lookup}"

export MOCK_COMPOSE_MODE=fail
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE scheduler)"
[ "${lookup%%$'\t'*}" = compose_error ] || fail "compose_error got ${lookup}"

export MOCK_COMPOSE_MODE=timeout
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE scheduler)"
[ "${lookup%%$'\t'*}" = timeout ] || fail "timeout got ${lookup}"

export MOCK_COMPOSE_MODE=permission
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE scheduler)"
[ "${lookup%%$'\t'*}" = permission ] || fail "permission got ${lookup}"

export MOCK_COMPOSE_MODE=invalid
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE scheduler)"
[ "${lookup%%$'\t'*}" = invalid ] || fail "invalid got ${lookup}"

export MOCK_COMPOSE_MODE=ok
COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE multi)"
[ "${lookup%%$'\t'*}" = multiple ] || fail "multiple got ${lookup}"

COMPOSE=( "$mock_compose" )
lookup="$(stability_compose_service_lookup COMPOSE missing)"
[ "${lookup%%$'\t'*}" = absent ] || fail "absent got ${lookup}"

# Cadeia preflight: compose_array_name COMPOSE (evita local -n compose_ref + compose_ref)
export MOCK_COMPOSE_MODE=health
COMPOSE=( "$mock_compose" )
if stability_service_health_rows COMPOSE >/dev/null; then
  :
else
  fail "health rows should succeed in mock"
fi

export MOCK_COMPOSE_MODE=health_fail
COMPOSE=( "$mock_compose" )
if stability_service_health_rows COMPOSE >/dev/null 2>/dev/null; then
  fail "health rows should fail on compose error"
fi

export MOCK_COMPOSE_MODE=health_empty
COMPOSE=( "$mock_compose" )
if stability_service_health_rows COMPOSE >/dev/null 2>/dev/null; then
  fail "health rows should fail when empty"
fi

echo OK compose_lookup

_stability_python() {
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import json' >/dev/null 2>&1; then
    printf '%s' python3
    return 0
  fi
  if command -v python >/dev/null 2>&1 && python -c 'import json' >/dev/null 2>&1; then
    printf '%s' python
    return 0
  fi
  return 1
}

echo "==> inspect_json sem Config.Env"
py="$(_stability_python || true)"
if [ -n "$py" ] && command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  cid="$(docker run -d --rm alpine:3.19 sleep 300)"
  trap 'docker rm -f "$cid" >/dev/null 2>&1 || true; rm -rf "$tmpdir"' EXIT
  json="$(stability_inspect_json "$cid")"
  printf '%s' "$json" | "$py" -c 'import json,sys
d=json.load(sys.stdin)
assert "Config" in d
assert "Env" not in (d.get("Config") or {})
assert "Env" not in d
print("OK sanitized")
' || fail "inspect_json leak"
  docker rm -f "$cid" >/dev/null 2>&1 || true
  trap 'rm -rf "$tmpdir"' EXIT
else
  echo "SKIP inspect_json (sem python/docker)"
fi

echo "==> redis heartbeat (descartável)"
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
  echo "SKIP redis heartbeat"
  echo "OK: test-scheduler-stability-lib-negative.sh"
  exit 0
fi

redis_pass="unit_test_redis_secret_32c_xx"
redis_cid="$(docker run -d --rm redis:7-alpine redis-server --requirepass "$redis_pass")"
trap 'docker rm -f "$redis_cid" >/dev/null 2>&1 || true; rm -rf "$tmpdir"' EXIT

env_file="${tmpdir}/redis.env"
cat >"$env_file" <<EOF
APP_NAME=NexShape
REDIS_PASSWORD=${redis_pass}
REDIS_DB=0
EOF

prefix="$(stability_laravel_redis_prefix "$env_file")"
now_ts="$(date +%s)"
docker exec -e "REDISCLI_AUTH=${redis_pass}" "$redis_cid" redis-cli SET "${prefix}nexshape:worker:heartbeat:queue" "$now_ts" >/dev/null

hb="$(stability_queue_heartbeat_ts "$redis_cid" "$redis_pass" "$env_file")"
[ "$hb" = "$now_ts" ] || fail "heartbeat esperado ${now_ts}, obteve ${hb}"

old_ts=$((now_ts - STABILITY_HEARTBEAT_MAX_AGE_SEC - 10))
docker exec -e "REDISCLI_AUTH=${redis_pass}" "$redis_cid" redis-cli SET "${prefix}nexshape:worker:heartbeat:queue" "$old_ts" >/dev/null
hb="$(stability_queue_heartbeat_ts "$redis_cid" "$redis_pass" "$env_file")"
[ "$hb" = STALE ] || fail "stale esperado, obteve ${hb}"

docker exec -e "REDISCLI_AUTH=${redis_pass}" "$redis_cid" redis-cli DEL "${prefix}nexshape:worker:heartbeat:queue" >/dev/null
docker exec -e "REDISCLI_AUTH=${redis_pass}" "$redis_cid" redis-cli SET "other_prefix_nexshape:worker:heartbeat:queue" "$now_ts" >/dev/null
docker exec -e "REDISCLI_AUTH=${redis_pass}" "$redis_cid" redis-cli SET "another_prefix_nexshape:worker:heartbeat:queue" "$((now_ts - 1))" >/dev/null
hb="$(stability_queue_heartbeat_ts "$redis_cid" "$redis_pass" "$env_file")"
[ "$hb" = AMBIG ] || fail "ambig esperado com múltiplas chaves, obteve ${hb}"

docker rm -f "$redis_cid" >/dev/null 2>&1 || true
trap 'rm -rf "$tmpdir"' EXIT

echo "OK redis heartbeat"
echo "OK: test-scheduler-stability-lib-negative.sh"