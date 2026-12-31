#!/usr/bin/env bash
# Rollback HTTPS: rollback-traefik + restauração .env (sem VPS, sem parar stack real).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

DYN="${TMP}/dynamic"
mkdir -p "$DYN"
FAKE="${DYN}/nexshape-staging.yaml"
echo "http: routers: {}" >"$FAKE"
chmod 600 "$FAKE"

export NEXSHAPE_TRAEFIK_DYNAMIC_DIR="$DYN"

echo "==> staging-ingress.sh rollback-traefik (dynamic descartável)"
bash "${ROOT}/docker/staging/staging-ingress.sh" rollback-traefik
[ ! -f "$FAKE" ] || { echo "FATAL: ficheiro dynamic não removido" >&2; exit 1; }
echo OK rollback-traefik

echo "==> Restauro .env.staging (passo 3 — estado pré-HTTPS)"
ENV_DIR="${TMP}/env"
mkdir -p "$ENV_DIR"
ACTIVE="${ENV_DIR}/.env.staging"
BACKUP="${ENV_DIR}/.env.staging.pre-ingress"

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"
STAGING_REPO_ROOT="$ROOT"
staging_ci_write_synthetic_env_to "$BACKUP"
printf '\nNEXSHAPE_STAGING_INGRESS=0\n' >>"$BACKUP"
chmod 600 "$BACKUP"

cp -a "$BACKUP" "$ACTIVE"
printf 'NEXSHAPE_STAGING_INGRESS=1\n' >>"$ACTIVE"
chmod 600 "$ACTIVE"

cp -a "$BACKUP" "$ACTIVE"
chmod 600 "$ACTIVE"
grep -E '^NEXSHAPE_STAGING_INGRESS=0$' "$ACTIVE" >/dev/null || {
    echo "FATAL: .env não restaurado para ingress=0 (conteúdo):" >&2
    grep NEXSHAPE_STAGING_INGRESS "$ACTIVE" >&2 || true
    exit 1
}
echo OK env restore

echo "==> staging-rollback-homolog-https.sh fail-fast sem backup"
set +e
NEXSHAPE_STAGING_ENV_ROLLBACK="" bash "${ROOT}/docker/staging/staging-rollback-homolog-https.sh" >/dev/null 2>&1
rc=$?
set -e
[ "$rc" -ne 0 ] || { echo "FATAL: rollback deveria falhar sem backup" >&2; exit 1; }
echo OK fail-fast rollback

echo "OK: test-staging-rollback-https-ci.sh"