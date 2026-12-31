#!/usr/bin/env bash
# Pré-voo e run rápido (5 min) em Compose descartável — não altera stack staging na VPS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${NEXSHAPE_PHP_IMAGE:-${NEXSHAPE_CI_PHP_IMAGE:-}}"

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

if ! command -v docker >/dev/null 2>&1; then
  staging_ci_forbid_skip "scheduler preflight docker"
  echo "SKIP: docker indisponível"
  exit 0
fi

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"
STAGING_REPO_ROOT="$ROOT"
staging_ci_provision_canonical_env_if_missing
cleanup() {
  staging_ci_cleanup_provisioned_canonical_env
}
trap cleanup EXIT

# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"
export STAGING_REPO_ROOT="$ROOT"
# shellcheck source=docker/staging/staging-guards.sh
. "${ROOT}/docker/staging/staging-guards.sh"

PROJECT="nexshape-stability-disposable-$$"
ENV_FILE="$(staging_ci_canonical_env_path)"
export ENV_FILE
STAGING_COMPOSE_PROJECT_NAME="$PROJECT"
PROJECT_NAME="$PROJECT"
staging_admin_entry_init
STAGING_COMPOSE_PROJECT_NAME="$PROJECT"
PROJECT_NAME="$PROJECT"
staging_admin_build_compose_cmd

if ! docker image inspect "${NEXSHAPE_CI_PHP_IMAGE:-nexshape-production-php:alpine-fc9d812}" >/dev/null 2>&1; then
  if [ -z "$IMAGE" ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    staging_ci_forbid_skip "imagens NexShape para preflight compose descartável"
    echo "SKIP: imagens NexShape ausentes — execute test-scheduler-stability-lib-negative.sh"
    exit 0
  fi
  export NEXSHAPE_PHP_IMAGE="$IMAGE"
else
  export NEXSHAPE_PHP_IMAGE="${NEXSHAPE_CI_PHP_IMAGE:-$IMAGE}"
fi

tear_down() {
  COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )
  "${COMPOSE[@]}" down -v --remove-orphans >/dev/null 2>&1 || true
}

trap 'tear_down; cleanup' EXIT

echo "==> Subindo stack descartável (${PROJECT})"
COMPOSE=( "${STAGING_COMPOSE_CMD[@]}" )
"${COMPOSE[@]}" up -d --wait >/dev/null

echo "==> Pré-voo (--preflight-only)"
export NEXSHAPE_STABILITY_EVIDENCE="${TMPDIR:-/tmp}/nexshape-stability-preflight-$$"
export NEXSHAPE_STAGING_ENV_FILE="$ENV_FILE"
env NEXSHAPE_STAGING_PROJECT="$PROJECT" STAGING_COMPOSE_PROJECT_NAME="$PROJECT" \
    bash "${ROOT}/docker/staging/test-scheduler-stability.sh" --preflight-only

if [ "${GITHUB_ACTIONS:-}" = "true" ]; then
  echo "OK: CI — apenas preflight (run 5 min INCONCLUSIVE não bloqueia; homolog 60 min permanece na VPS)"
else
  echo "==> Run rápido 5 min"
  env NEXSHAPE_STAGING_PROJECT="$PROJECT" STAGING_COMPOSE_PROJECT_NAME="$PROJECT" \
      bash "${ROOT}/docker/staging/test-scheduler-stability.sh" 5 60
fi

echo "OK: test-scheduler-stability-preflight-docker.sh"