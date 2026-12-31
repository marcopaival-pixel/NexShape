#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PY="${ROOT}/docker/staging/validate-staging-https-env.py"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

HOST="homolog-nexshape.paivatech.com.br"

cat >"$TMP" <<EOF
APP_URL=https://${HOST}
APP_PUBLIC_URL=https://${HOST}
SESSION_SECURE_COOKIE=true
SESSION_DOMAIN=${HOST}
SANCTUM_STATEFUL_DOMAINS=${HOST},127.0.0.1
TRUSTED_PROXIES=172.28.0.2/32
REVERB_ALLOWED_ORIGINS=${HOST}
REVERB_SCHEME=https
EOF

python3 "$PY" "$TMP"

cat >"$TMP" <<EOF
APP_URL=http://127.0.0.1:18081
SESSION_SECURE_COOKIE=false
SANCTUM_STATEFUL_DOMAINS=127.0.0.1
TRUSTED_PROXIES=
EOF

set +e
python3 "$PY" "$TMP" >/dev/null 2>&1
rc=$?
set -e
[ "$rc" -ne 0 ] || { echo "FATAL: esperava falha com APP_URL local" >&2; exit 1; }

echo "OK: test-staging-https-env.sh"