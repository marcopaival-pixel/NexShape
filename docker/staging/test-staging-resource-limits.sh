#!/usr/bin/env bash
# Regressão obrigatória — overlay resource-limits + ingress.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
FIX_VALID="${ROOT}/docker/staging/fixtures/compose-effective-valid.json"
FIX_INGRESS="${ROOT}/docker/staging/fixtures/compose-effective-ingress.json"
FIX_MISSING="${ROOT}/docker/staging/fixtures/compose-effective-missing-resource-limits.json"
VALIDATOR="${ROOT}/docker/staging/validate-compose-resource-limits.py"
CONFIG_VALIDATOR="${ROOT}/docker/staging/validate-compose-config.py"
GUARDS="${ROOT}/docker/staging/staging-guards.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

run_python3() {
    command -v python3 >/dev/null 2>&1 && python3 "$@" && return
    py -3 "$@"
}

expect_fail() {
    local label="$1"
    shift
    set +e
    "$@" >/dev/null 2>&1
    local rc=$?
    set -e
    [ "$rc" -ne 0 ] || { echo "FATAL: esperava falha: $label" >&2; exit 1; }
    echo "OK fail-fast: $label"
}

echo "==> modo SSH: limites nos 7 serviços"
run_python3 "$CONFIG_VALIDATOR" "$FIX_VALID"
run_python3 "$VALIDATOR" "$FIX_VALID"

echo "==> modo ingress: limites + topologia"
run_python3 "$CONFIG_VALIDATOR" "$FIX_INGRESS"
run_python3 "$VALIDATOR" "$FIX_INGRESS"

echo "==> ingress guards (fixture com limites)"
MOCK="cat \"${FIX_INGRESS}\""
ENV_EX="${ROOT}/docker/env.staging.example"
NEXSHAPE_STAGING_INGRESS=1 \
    ENV_FILE="$ENV_EX" CANONICAL_ENV="$ENV_EX" \
    PROJECT_NAME=nexshape-staging-1 STAGING_COMPOSE_PROJECT_NAME=nexshape-staging-1 \
    NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
    NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK" \
    bash -c "source '$GUARDS'; assert_compose_effective_config"
echo OK ingress guards + resource-limits

expect_fail "sem overlay resource-limits" run_python3 "$VALIDATOR" "$FIX_MISSING"

BAD="${TMP}/compose-bad-limits.json"
run_python3 - "$FIX_VALID" "$BAD" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
sched = data["services"]["scheduler"]["deploy"]["resources"]["limits"]
sched.pop("pids", None)
Path(sys.argv[2]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
expect_fail "limites incompletos (scheduler sem pids)" run_python3 "$VALIDATOR" "$BAD"

WRONG="${TMP}/compose-wrong-limits.json"
run_python3 - "$FIX_VALID" "$WRONG" <<'PY'
import json, sys
from pathlib import Path
data = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
del data["services"]["scheduler"]["deploy"]["resources"]["limits"]["memory"]
Path(sys.argv[2]).write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
PY
expect_fail "memory ausente no scheduler" run_python3 "$VALIDATOR" "$WRONG"

echo "OK: test-staging-resource-limits.sh"