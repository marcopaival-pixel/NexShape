#!/usr/bin/env bash
# Resolve digests linux/amd64 das bases oficiais PHP Alpine (CLI e FPM separados).
set -euo pipefail

PHP_VERSION="${PHP_VERSION:-8.3}"

resolve_digest() {
    local variant="$1"
    local ref="docker.io/library/php:${PHP_VERSION}-${variant}-alpine"
    docker buildx imagetools inspect "$ref" --format '{{json .}}' \
        | python3 -c "
import json, sys
data = json.load(sys.stdin)
for m in data.get('manifests', []):
    p = m.get('platform', {})
    if p.get('os') == 'linux' and p.get('architecture') == 'amd64':
        print(m['digest'])
        break
else:
    d = data.get('digest') or (data.get('manifest', {}) or {}).get('digest')
    if d:
        print(d)
    else:
        sys.exit('amd64 manifest not found')
"
}

CLI_DIGEST="$(resolve_digest cli)"
FPM_DIGEST="$(resolve_digest fpm)"

echo "# PHP ${PHP_VERSION}-alpine — linux/amd64 ($(date -u +%Y-%m-%dT%H:%MZ))"
echo "PHP_CLI_DIGEST=sha256:${CLI_DIGEST#sha256:}"
echo "PHP_FPM_DIGEST=sha256:${FPM_DIGEST#sha256:}"

if [ "$CLI_DIGEST" = "$FPM_DIGEST" ]; then
    echo "WARN: CLI and FPM digests are identical — verify variants differ" >&2
fi