#!/usr/bin/env bash
# Testes locais dos mecanismos de proteção do staging 1.
#   bash docker/staging/test-staging-ops.sh
set -euo pipefail

export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OPS="${ROOT}/docker/staging/staging-ops.sh"
GUARDS="${ROOT}/docker/staging/staging-guards.sh"
FIXTURE_JSON="${ROOT}/docker/staging/fixtures/compose-effective-valid.json"
FIXTURE_ROLLBACK="${ROOT}/docker/staging/fixtures/compose-effective-rollback-poc.json"
FIXTURE_BAD_IMAGE="${ROOT}/docker/staging/fixtures/compose-effective-invalid-php-image.json"
NETWORK_OVERRIDE="${ROOT}/docker/compose.staging.network-internal.yaml"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

run_python3() {
    if command -v python3 >/dev/null 2>&1 && python3 -c "import sys" >/dev/null 2>&1; then
        python3 "$@"
        return
    fi
    if command -v py >/dev/null 2>&1; then
        py -3 "$@"
        return
    fi
    echo "FATAL: python3 ou py -3 necessário para testes de validate-compose-config" >&2
    exit 1
}

echo "==> bash -n"
bash -n "$OPS"
bash -n "$GUARDS"
bash -n "${ROOT}/docker/staging/staging-compose-lib.sh"
bash -n "${ROOT}/docker/staging/scheduler-stability-lib.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-selftest.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-lib-negative.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-preflight-docker.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-disposable-project-contract.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-sample-contract.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-accelerated-modalities.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-stability-proc-uid-docker.sh"
bash -n "${ROOT}/docker/staging/test-scheduler-failure-docker.sh"
bash -n "${ROOT}/docker/staging/scan-staging-homolog-images.sh"
bash -n "${ROOT}/docker/staging/test-staging-homolog-scan.sh"
bash -n "${ROOT}/docker/staging/test-staging-homolog-scan-docker-integration.sh"
bash -n "${ROOT}/docker/staging/staging-rollback-homolog-https.sh"
bash -n "${ROOT}/docker/staging/staging-ingress.sh"
bash -n "${ROOT}/docker/staging/staging-ingress-lib.sh"
bash -n "${ROOT}/docker/staging/staging-proxy-network-reconcile.sh"
bash -n "${ROOT}/docker/staging/staging-https-env-lib.sh"
bash -n "${ROOT}/docker/staging/test-staging-resource-limits.sh"
bash -n "${ROOT}/docker/staging/regenerate-compose-fixtures.sh"
bash -n "${ROOT}/docker/staging/staging-compose-diagnose.sh"
bash -n "${ROOT}/docker/staging/test-staging-compose-merge-negative.sh"
bash -n "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"
bash -n "${ROOT}/docker/staging/test-staging-ci-synthetic-env.sh"
bash -n "${ROOT}/docker/staging/test-staging-compose-merge.sh"
bash -n "${ROOT}/docker/staging/test-staging-allowlist-fc9d812.sh"
bash -n "${ROOT}/docker/staging/validate-docker-hostconfig.sh"
bash -n "${ROOT}/docker/staging/ci-provision-fc9d812-images.sh"
bash -n "${ROOT}/docker/staging/test-staging-debug-bootstrap.sh"
bash -n "${ROOT}/docker/staging/test-staging-rollback-https-ci.sh"
echo OK syntax

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

write_valid_env() {
    staging_ci_write_synthetic_env_to "$1"
}

MOCK_COMPOSE_CONFIG_CMD="cat \"${FIXTURE_JSON}\""

run_guards() {
    ENV_FILE="$1" CANONICAL_ENV="$1" \
        COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
        COMPOSE_NETWORK_ISOLATION="$NETWORK_OVERRIDE" \
        PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
        bash -c "source '$GUARDS'; require_staging_guards"
}

expect_fail() {
    local label="$1"
    shift
    set +e
    "$@" >/dev/null 2>&1
    local rc=$?
    set -e
    if [ "$rc" -eq 0 ]; then
        echo "FATAL: esperava falha: $label" >&2
        exit 1
    fi
    echo "OK fail-fast: $label"
}

ENV_OK="${TMP}/.env.staging"
write_valid_env "$ENV_OK"

echo "==> validate-compose-config.py (fixture VPS)"
run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$FIXTURE_JSON"
run_python3 "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$FIXTURE_JSON"
run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$FIXTURE_ROLLBACK"
FIXTURE_INGRESS="${ROOT}/docker/staging/fixtures/compose-effective-ingress.json"
if [ -f "$FIXTURE_INGRESS" ]; then
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$FIXTURE_INGRESS"
    run_python3 "${ROOT}/docker/staging/validate-compose-resource-limits.py" "$FIXTURE_INGRESS"
fi
echo OK fixture VPS + rollback alpine-poc + ingress

echo "==> resource limits regressão (positivo/negativo)"
bash "${ROOT}/docker/staging/test-staging-resource-limits.sh"

echo "==> allowlist imagens fc9d812 (commit fc9d8122…)"
bash "${ROOT}/docker/staging/test-staging-allowlist-fc9d812.sh"

expect_fail "imagem :latest não autorizada" \
    run_python3 "${ROOT}/docker/staging/validate-compose-config.py" "$FIXTURE_BAD_IMAGE"

echo "==> parse_users_table_count_output (regressão seed)"
# shellcheck source=docker/staging/staging-guards.sh
source "$GUARDS"
count="$(parse_users_table_count_output 0 "3")"
[ "$count" = "3" ] || { echo "FATAL: contagem 3" >&2; exit 1; }
count="$(parse_users_table_count_output 0 "0")"
[ "$count" = "0" ] || { echo "FATAL: contagem 0" >&2; exit 1; }
expect_fail "erro MySQL não vira zero" parse_users_table_count_output 1 "ERROR 1045"
expect_fail "tabela users inexistente (-1)" parse_users_table_count_output 0 "-1"
expect_fail "saída não numérica" parse_users_table_count_output 0 "null"
echo OK users_table_count

echo "==> guards válidos"
run_guards "$ENV_OK"
echo OK guards válidos

echo "==> require_staging_guards + retorno (regressão trap json_tmp)"
ENV_FILE="$ENV_OK" CANONICAL_ENV="$ENV_OK" \
    COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
    COMPOSE_NETWORK_ISOLATION="$NETWORK_OVERRIDE" \
    PROJECT_NAME=nexshape-staging-1 \
    NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
    NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
    bash -c "set -euo pipefail; source '$GUARDS'; require_staging_guards; echo POST_REQUIRE_GUARDS"
echo OK regressão json_tmp

ENV_BAD_DB="${TMP}/bad-db.env"
write_valid_env "$ENV_BAD_DB"
sed -i.bak 's|^DB_DATABASE=.*|DB_DATABASE=projetoacademia|' "$ENV_BAD_DB"
rm -f "${ENV_BAD_DB}.bak"
expect_fail "DB_DATABASE produção" run_guards "$ENV_BAD_DB"

ENV_CHANGE="${TMP}/change.env"
write_valid_env "$ENV_CHANGE"
sed -i.bak 's|^DB_PASSWORD=.*|DB_PASSWORD=CHANGE_ME_staging_db|' "$ENV_CHANGE"
rm -f "${ENV_CHANGE}.bak"
expect_fail "CHANGE_ME" run_guards "$ENV_CHANGE"

ENV_CANON="${TMP}/canonical.env"
write_valid_env "$ENV_CANON"
expect_fail "NEXSHAPE_STAGING_ENV_FILE não canónico" \
    env ENV_FILE="$ENV_CANON" CANONICAL_ENV="${ROOT}/docker/.env.staging" COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
        bash -c "source '$GUARDS'; ENV_FILE='$ENV_CANON'; CANONICAL_ENV='${ROOT}/docker/.env.staging'; require_staging_guards"

expect_fail "mock compose sem ALLOW" \
    env ENV_FILE="$ENV_OK" CANONICAL_ENV="$ENV_OK" \
    COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
    COMPOSE_NETWORK_ISOLATION="$NETWORK_OVERRIDE" \
    PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
        bash -c "source '$GUARDS'; require_staging_guards"

echo "==> snapshot externo vs export interno (regressão PR #31)"
expect_fail "NEXSHAPE_STAGING_PROJECT exportado no shell" \
    env NEXSHAPE_STAGING_PROJECT=nexshape-staging-1 ENV_FILE="$ENV_OK" CANONICAL_ENV="$ENV_OK" \
        COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
        PROJECT_NAME=nexshape-staging-1 \
        NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 \
        NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
        bash -c "source '$GUARDS'; staging_admin_entry_init; require_staging_guards"
expect_fail "NEXSHAPE_STAGING_PROJECT projeto não autorizado" \
    env NEXSHAPE_STAGING_PROJECT=nexshape-production COMPOSE_FILE="${ROOT}/docker/compose.staging.yaml" \
        ENV_FILE="$ENV_OK" CANONICAL_ENV="$ENV_OK" PROJECT_NAME=nexshape-production \
        NEXSHAPE_STAGING_ALLOW_MOCK_COMPOSE_CONFIG=1 NEXSHAPE_STAGING_COMPOSE_CONFIG_CMD="$MOCK_COMPOSE_CONFIG_CMD" \
        bash -c "source '$GUARDS'; STAGING_COMPOSE_PROJECT_NAME=nexshape-production; PROJECT_NAME=nexshape-production; staging_admin_entry_init; require_staging_guards"
echo "OK snapshot/regressão interna"

echo "==> staging-ops validate-config (entrypoint real, shell limpo)"
staging_ci_provision_canonical_env_if_missing
if command -v docker >/dev/null 2>&1; then
    canonical="$(staging_ci_canonical_env_path)"
    chmod 600 "$canonical" 2>/dev/null || true
    env_mode="$(stat -c '%a' "$canonical" 2>/dev/null || stat -f '%OLp' "$canonical" 2>/dev/null || echo "")"
    if [ -n "$env_mode" ] && [ "$env_mode" != "600" ]; then
        echo "SKIP: validate-config entrypoint (permissões ${env_mode} em ${canonical} — CI Linux executa completo)"
    else
        unset NEXSHAPE_STAGING_PROJECT
        unset COMPOSE_PROFILES
        bash "$OPS" validate-config
        expect_fail "validate-config com NEXSHAPE_STAGING_PROJECT no shell" \
            env NEXSHAPE_STAGING_PROJECT=nexshape-staging-1 bash "$OPS" validate-config
        echo OK validate-config entrypoint
    fi
else
    echo "SKIP: docker ausente — validate-config entrypoint"
fi

echo "==> generate-env (stdout)"
out="$(bash "$OPS" generate-env)"
echo "$out" | grep -q '^APP_KEY=base64:' || { echo "FATAL: sem APP_KEY" >&2; exit 1; }
echo OK generate-env

echo "==> resource limits overlay (estrutura)"
grep -q 'SCHEDULER_MEMORY_LIMIT:-512M' "${ROOT}/docker/compose.staging.resource-limits.yaml"
grep -q 'SCHEDULER_PIDS_LIMIT:-64' "${ROOT}/docker/compose.staging.resource-limits.yaml"
run_python3 -c "
import json, pathlib, re
text = pathlib.Path('${ROOT}/docker/compose.staging.resource-limits.yaml').read_text(encoding='utf-8')
for svc in ('scheduler', 'queue', 'php', 'mysql', 'redis'):
    if f'{svc}:' not in text:
        raise SystemExit(f'serviço {svc} ausente no overlay de limites')
print('OK yaml structure')
"
echo OK resource limits

echo "==> tags VPS em env.staging.example"
grep -q 'nexshape-production-php:alpine-79e1914' "${ROOT}/docker/env.staging.example"
grep -q 'alpine-4b72297' "${ROOT}/docker/env.staging.example"
grep -q 'nexshape-production-web:4b72297' "${ROOT}/docker/env.staging.example"
grep -q 'nexshape-production-mysql:c197221' "${ROOT}/docker/env.staging.example"
grep -q 'nexshape-production-redis:c197221' "${ROOT}/docker/env.staging.example"
grep -q 'NEXSHAPE_PULL_POLICY=never' "${ROOT}/docker/env.staging.example"
echo OK tags

echo "==> ci synthetic env (provision/cleanup)"
bash "${ROOT}/docker/staging/test-staging-ci-synthetic-env.sh"

echo "==> compose merge negative (fixtures/diagnose)"
bash "${ROOT}/docker/staging/test-staging-compose-merge-negative.sh"

echo "==> compose merge (docker, se disponível)"
export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1
bash "${ROOT}/docker/staging/test-staging-compose-merge.sh"

echo "==> scheduler stability selftest"
# PR #32: proc count via tr+NUL (dash/BusyBox) — ver stability-count-artisan.sh
bash "${ROOT}/docker/staging/test-scheduler-stability-selftest.sh"

echo "==> scheduler stability sample contract (PR #37)"
bash "${ROOT}/docker/staging/test-scheduler-stability-sample-contract.sh"

echo "==> scheduler stability modalidades aceleradas"
bash "${ROOT}/docker/staging/test-scheduler-stability-accelerated-modalities.sh"

echo "==> scheduler stability lib negative"
bash "${ROOT}/docker/staging/test-scheduler-stability-lib-negative.sh"

_ci_php_image="${NEXSHAPE_CI_PHP_IMAGE:-nexshape-production-php:alpine-fc9d812}"

run_sched_docker() {
    env NEXSHAPE_PHP_IMAGE="$_ci_php_image" NEXSHAPE_CI_PHP_IMAGE="$_ci_php_image" bash "$@"
}

echo "==> scheduler stability proc uid (Docker obrigatorio)"
if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
        echo "FATAL: Docker obrigatório no CI para test-scheduler-stability-proc-uid-docker.sh" >&2
        exit 1
    fi
    echo "SKIP: Docker indisponível — proc uid fixture (CI Linux executa)"
else
    run_sched_docker "${ROOT}/docker/staging/test-scheduler-stability-proc-uid-docker.sh"
fi

echo "==> scheduler stability docker (opcional)"
run_sched_docker "${ROOT}/docker/staging/test-scheduler-stability-docker.sh"

echo "==> scheduler stability queue recycle (teste acelerado)"
run_sched_docker "${ROOT}/docker/staging/test-scheduler-stability-queue-recycle-docker.sh"

echo "==> scheduler stability disposable project contract"
bash "${ROOT}/docker/staging/test-scheduler-stability-disposable-project-contract.sh"

echo "==> scheduler stability preflight docker (stack descartável)"
run_sched_docker "${ROOT}/docker/staging/test-scheduler-stability-preflight-docker.sh"

echo "==> debug-bootstrap (bloqueio remoto)"
run_sched_docker "${ROOT}/docker/staging/test-staging-debug-bootstrap.sh"

echo "==> rollback HTTPS (CI dry-run traefik + env)"
bash "${ROOT}/docker/staging/test-staging-rollback-https-ci.sh"

echo "==> ingress HTTPS (validadores)"
bash "${ROOT}/docker/staging/test-staging-ingress.sh"

echo "OK: test-staging-ops.sh"