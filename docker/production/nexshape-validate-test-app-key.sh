#!/bin/sh
# Garante APP_KEY sintética com 32 bytes (AES-256-CBC Laravel).
set -eu

key="${NEXSHAPE_TEST_APP_KEY:-${APP_KEY:-}}"
if [ -z "$key" ]; then
    echo "FATAL: NEXSHAPE_TEST_APP_KEY ou APP_KEY não definida" >&2
    exit 1
fi

export NEXSHAPE_TEST_APP_KEY="$key"
export APP_KEY="$key"
php -r '
$key = getenv("NEXSHAPE_TEST_APP_KEY") ?: getenv("APP_KEY");
if ($key === false || $key === "") {
    fwrite(STDERR, "FATAL: empty key\n");
    exit(1);
}
if (!str_starts_with($key, "base64:")) {
    fwrite(STDERR, "FATAL: test APP_KEY must use base64: prefix\n");
    exit(1);
}
$raw = base64_decode(substr($key, 7), true);
if ($raw === false || strlen($raw) !== 32) {
    fwrite(STDERR, "FATAL: APP_KEY must decode to 32 bytes, got " . ($raw === false ? 0 : strlen($raw)) . "\n");
    exit(1);
}
'