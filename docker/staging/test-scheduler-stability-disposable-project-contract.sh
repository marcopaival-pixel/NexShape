#!/usr/bin/env bash
# Regressão: projeto Compose descartável (CI) vs canónico nexshape-staging-1 — sem stack Docker completa.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"
# shellcheck source=docker/staging/staging-guards.sh
. "${ROOT}/docker/staging/staging-guards.sh"
# shellcheck source=docker/staging/scheduler-stability-lib.sh
. "${ROOT}/docker/staging/scheduler-stability-lib.sh"

fail() {
  echo "FATAL: $1" >&2
  exit 1
}

echo "==> staging_compose_resolve_project_name (prioridade STAGING_COMPOSE_PROJECT_NAME)"
STAGING_COMPOSE_PROJECT_NAME=nexshape-stability-disposable-test
PROJECT_NAME=nexshape-staging-1
export NEXSHAPE_STAGING_PROJECT=ignored_if_compose_set
got="$(staging_compose_resolve_project_name)"
[ "$got" = nexshape-stability-disposable-test ] || fail "resolve compose name: ${got}"

echo "==> regressão ordem: staging_admin_entry_init antes de PROJECT_NAME (bug 93447c9)"
unset STAGING_COMPOSE_PROJECT_NAME PROJECT_NAME NEXSHAPE_STAGING_PROJECT COMPOSE_PROJECT_NAME
PROJECT="nexshape-stability-disposable-ci"
ENV_FILE="${ROOT}/docker/env.staging.example"
export ENV_FILE STAGING_REPO_ROOT="$ROOT"
staging_admin_entry_init
if [ "${STAGING_COMPOSE_PROJECT_NAME:-}" != "nexshape-staging-1" ]; then
  fail "init sem projeto pré-definido deve voltar ao canónico (got ${STAGING_COMPOSE_PROJECT_NAME:-<unset>})"
fi
staging_compose_bind_ephemeral_project "$PROJECT"
staging_admin_entry_init
staging_compose_bind_ephemeral_project "$PROJECT"
got="$(staging_compose_resolve_project_name)"
[ "$got" = "$PROJECT" ] || fail "bind após init: ${got}"
STAGING_COMPOSE_CMD=()
staging_compose_build_cmd || fail "build_cmd"
case " ${STAGING_COMPOSE_CMD[*]} " in
  *" -p ${PROJECT} "*) ;;
  *) fail "STAGING_COMPOSE_CMD sem -p ${PROJECT}: ${STAGING_COMPOSE_CMD[*]}" ;;
esac

echo "==> stability_compose_cmd_project_name"
COMPOSE=(docker compose -p nexshape-stability-disposable-parsed -f docker/compose.staging.yaml)
got="$(stability_compose_cmd_project_name COMPOSE)"
[ "$got" = nexshape-stability-disposable-parsed ] || fail "parse -p: ${got}"

echo "==> guards produção: projeto não canónico continua bloqueado"
ENV_CANON="${ROOT}/docker/env.staging.example"
if CANONICAL_ENV="$ENV_CANON" ENV_FILE="$ENV_CANON" \
    STAGING_COMPOSE_PROJECT_NAME=nexshape-production PROJECT_NAME=nexshape-production \
    bash -c "source '${ROOT}/docker/staging/staging-guards.sh'; staging_admin_entry_init; require_staging_guards" \
    >/dev/null 2>&1; then
  fail "require_staging_guards deveria rejeitar nexshape-production"
fi
echo OK guards_reject_noncanonical

echo "OK: test-scheduler-stability-disposable-project-contract.sh"