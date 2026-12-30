#!/usr/bin/env bash
# Valida imagens PHP+Web da homolog HTTPS (manifests, Vite, ausência de localhost público).
set -euo pipefail

PHP_IMAGE="${1:?uso: validate-staging-homolog-build.sh <php-image> <web-image>}"
WEB_IMAGE="${2:?}"
HOMOLOG_HOST="${NEXSHAPE_HOMOLOG_HOST:-homolog-nexshape.paivatech.com.br}"

echo "==> Labels / CODE_SHA"
docker inspect "$PHP_IMAGE" --format 'PHP version={{index .Config.Labels "org.opencontainers.image.version"}}'
docker inspect "$WEB_IMAGE" --format 'WEB version={{index .Config.Labels "org.opencontainers.image.version"}}'

echo "==> Manifest build (web)"
docker run --rm "$WEB_IMAGE" sh -c 'ls -la /var/www/html/public/build/manifest.json && head -c 400 /var/www/html/public/build/manifest.json'

echo "==> VITE_REVERB no bundle"
docker run --rm "$WEB_IMAGE" sh -c "grep -rho '${HOMOLOG_HOST}' public/build/assets/*.js 2>/dev/null | head -1" \
    | grep -q "${HOMOLOG_HOST}" || { echo "FATAL: host homolog ausente nos assets" >&2; exit 1; }

echo "==> Ausência de endpoints públicos localhost no build"
bad="$(docker run --rm "$WEB_IMAGE" sh -c 'grep -El "127\\.0\\.0\\.1|localhost" public/build/assets/*.js 2>/dev/null | head -5' || true)"
if [ -n "$bad" ]; then
    echo "FATAL: referências loopback no bundle:" >&2
    echo "$bad" >&2
    exit 1
fi

echo "==> Hash manifest (comparação PHP vs Web — deve coincidir)"
php_hash="$(docker run --rm "$PHP_IMAGE" sh -c 'sha256sum /var/www/html/public/build/manifest.json 2>/dev/null | awk "{print \$1}"' || true)"
web_hash="$(docker run --rm "$WEB_IMAGE" sh -c 'sha256sum /var/www/html/public/build/manifest.json 2>/dev/null | awk "{print \$1}"' || true)"
if [ -z "$php_hash" ] || [ -z "$web_hash" ]; then
    echo "FATAL: manifest ausente numa das imagens" >&2
    exit 1
fi
if [ "$php_hash" != "$web_hash" ]; then
    echo "FATAL: manifest PHP ($php_hash) ≠ Web ($web_hash)" >&2
    exit 1
fi
echo "manifest sha256: $php_hash"

echo "OK: validate-staging-homolog-build"