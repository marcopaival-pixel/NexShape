#!/usr/bin/env bash
# Garante que debug-bootstrap.php nega clientes não-localhost (PHP + smoke na imagem NexShape).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PHP_FILE="${ROOT}/backend/public/debug-bootstrap.php"
IMAGE="${NEXSHAPE_PHP_IMAGE:-${NEXSHAPE_CI_PHP_IMAGE:-}}"

echo "==> Fonte: guarda REMOTE_ADDR localhost-only"
grep -q "127.0.0.1" "$PHP_FILE" || { echo "FATAL: guarda 127.0.0.1 ausente" >&2; exit 1; }
grep -q "403" "$PHP_FILE" || { echo "FATAL: resposta 403 ausente" >&2; exit 1; }
echo OK fonte

# shellcheck source=docker/staging/ci-synthetic-staging-env.sh
. "${ROOT}/docker/staging/ci-synthetic-staging-env.sh"

if [ -z "$IMAGE" ] || ! command -v docker >/dev/null 2>&1; then
    staging_ci_forbid_skip "debug-bootstrap smoke Docker (imagem PHP)"
    echo "SKIP: docker/imagem PHP"
    exit 0
fi
staging_ci_require_image_local "$IMAGE" || exit 0

APP_KEY="${NEXSHAPE_TEST_APP_KEY:-base64:eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHg=}"

echo "==> Imagem PHP: REMOTE_ADDR remoto → Forbidden"
docker run --rm --entrypoint php -e "APP_KEY=${APP_KEY}" -e APP_ENV=staging "$IMAGE" -r '
$_SERVER["REMOTE_ADDR"] = "203.0.113.50";
ob_start();
include "/var/www/html/public/debug-bootstrap.php";
$body = ob_get_clean();
if ($body !== "Forbidden") {
    fwrite(STDERR, "FATAL: esperado Forbidden, obteve: ".$body."\n");
    exit(1);
}
' || { echo "FATAL: smoke remoto falhou" >&2; exit 1; }

echo "==> default.conf: sem location dedicada que exponha sem passar pelo PHP"
CONF="${ROOT}/docker/production/nginx/default.conf"
if grep -qE 'location.*/debug-bootstrap' "$CONF"; then
    echo "FATAL: location explícita para debug-bootstrap em nginx" >&2
    exit 1
fi
echo OK nginx sem bypass

echo "OK: test-staging-debug-bootstrap.sh"