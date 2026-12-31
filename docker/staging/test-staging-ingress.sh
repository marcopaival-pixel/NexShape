#!/usr/bin/env bash
# Testes automatizados — ingresso HTTPS staging (sem VPS).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TEMPLATE="${ROOT}/docker/traefik/nexshape-staging.yaml.template"
INGRESS_FIXTURE="${ROOT}/docker/staging/fixtures/compose-effective-ingress.json"
VALID_JSON="${ROOT}/docker/staging/fixtures/compose-effective-valid.json"
GUARDS="${ROOT}/docker/staging/staging-guards.sh"
NETWORK_OVERRIDE="${ROOT}/docker/compose.staging.network-internal.yaml"
INGRESS_OVERRIDE="${ROOT}/docker/compose.staging.ingress.yaml"

run_python3() {
    if command -v python3 >/dev/null 2>&1; then
        python3 "$@"
        return
    fi
    if command -v py >/dev/null 2>&1; then
        py -3 "$@"
        return
    fi
    echo "FATAL: python3 necessário" >&2
    exit 1
}

echo "==> validate-traefik-dynamic.py"
run_python3 "${ROOT}/docker/staging/validate-traefik-dynamic.py" "$TEMPLATE"

echo "==> validate-compose-config.py (modo ingress)"
run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$INGRESS_FIXTURE"

echo "==> validate-compose-config.py (modo legado SSH)"
run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$VALID_JSON"

echo "==> guards com NEXSHAPE_STAGING_INGRESS=1 (fixture ingress)"
MOCK="cat \"${INGRESS_FIXTURE}\""
ENV_EX="${ROOT}/docker/env.staging.example"
NEXSHAPE_STAGING_INGRESS=1 \
    COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
    COMPOSE_NETWORK_ISOLATION="$NETWORK_OVERRIDE" \
    COMPOSE_INGRESS_OVERRIDE="$INGRESS_OVERRIDE" \
    ENV_FILE="$ENV_EX" CANONICAL_ENV="$ENV_EX" \
    PROJECT_NAME=nexshape-staging-1 \
    NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
    NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK" \
    bash -c "source '$GUARDS'; assert_compose_effective_config"
echo OK guards ingress mock

echo "==> ausência de credenciais no template Traefik"
if grep -E 'users:\s*\[|\$2[aby]\$|apr1' "$TEMPLATE" >/dev/null 2>&1; then
    echo "FATAL: possível hash no template" >&2
    exit 1
fi
echo OK sem credenciais

echo "==> compose ingress: apenas web/reverb na rede externa"
run_python3 - "$INGRESS_FIXTURE" <<'PY'
import json, sys
cfg = json.load(open(sys.argv[1], encoding="utf-8"))
ingress = "nexshape-staging-ingress"
for name, svc in cfg["services"].items():
    nets = set((svc.get("networks") or {}).keys())
    if name in ("web", "reverb"):
        assert nets == {"nexshape-staging", ingress}, name
    else:
        assert nets == {"nexshape-staging"}, name
print("OK isolamento serviços")
PY

echo "==> validate-staging-https-env.py"
bash "${ROOT}/docker/staging/test-staging-https-env.sh"

echo "==> validate-trusted-proxies.py"
run_python3 "${ROOT}/docker/staging/validate-trusted-proxies.py" "172.28.0.0/24"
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
expect_fail "wildcard" run_python3 "${ROOT}/docker/staging/validate-trusted-proxies.py" "*" --ingress-required
expect_fail "CIDR amplo" run_python3 "${ROOT}/docker/staging/validate-trusted-proxies.py" "10.0.0.0/8" --ingress-required

echo "OK: test-staging-ingress.sh"