#!/usr/bin/env bash
# Regenera fixtures compose-effective-*.json a partir do merge real (requer Docker).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GEN="${ROOT}/docker/staging/fixtures/.gen-tmp"
mkdir -p "$GEN"

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"
export STAGING_REPO_ROOT="$ROOT"
staging_ci_write_synthetic_env_to "${GEN}/.env.staging"

export ENV_FILE="${GEN}/.env.staging"
export STAGING_COMPOSE_PROJECT_NAME=nexshape-staging-1
# shellcheck source=docker/staging/staging-compose-lib.sh
. "${ROOT}/docker/staging/staging-compose-lib.sh"

staging_compose_build_cmd
"${STAGING_COMPOSE_CMD[@]}" config --format json >"${GEN}/compose-ssh.json"

export NEXSHAPE_STAGING_INGRESS=1
staging_compose_build_cmd
"${STAGING_COMPOSE_CMD[@]}" config --format json >"${GEN}/compose-ingress.json"

export NEXSHAPE_STAGING_REQUIRE_RESOURCE_LIMITS=1
python3 "${ROOT}/docker/staging/validate-compose-resource-limits.py" "${GEN}/compose-ssh.json"
python3 "${ROOT}/docker/staging/validate-compose-config.py" "${GEN}/compose-ssh.json"
python3 "${ROOT}/docker/staging/validate-compose-config.py" "${GEN}/compose-ingress.json"

GEN="$GEN" python3 "${ROOT}/docker/staging/regenerate-compose-fixtures-write.py"
rm -rf "$GEN"
echo "OK: regenerate-compose-fixtures.sh"