#!/bin/sh
# Barreira obrigatória no build php-runtime (linux/amd64). Falha o build se a base ou binários estiverem 32-bit.
set -eu

ARCH="$(dpkg --print-architecture 2>/dev/null || echo unknown)"
if [ "$ARCH" != "amd64" ]; then
    echo "FATAL: dpkg architecture is '$ARCH', expected amd64" >&2
    exit 1
fi

php -r 'if (PHP_INT_SIZE !== 8) { fwrite(STDERR, "FATAL: PHP is not 64-bit (PHP_INT_SIZE=".PHP_INT_SIZE.")\n"); exit(1); }'

if ! command -v php-fpm >/dev/null 2>&1; then
    echo "FATAL: php-fpm not found in PATH" >&2
    exit 1
fi

for ext in bcmath curl exif fileinfo gd intl mbstring pcntl pdo_mysql redis xml zip; do
    if ! php -m | tr '[:upper:]' '[:lower:]' | grep -qx "$ext"; then
        echo "FATAL: missing PHP extension: $ext" >&2
        exit 1
    fi
done

if ! php -m | grep -qi opcache; then
    echo "FATAL: missing PHP extension: opcache" >&2
    exit 1
fi

if ! gosu nobody true >/dev/null 2>&1; then
    echo "FATAL: gosu failed or wrong architecture" >&2
    exit 1
fi

if command -v curl >/dev/null 2>&1; then
    echo "FATAL: curl CLI must not be present in php-runtime (use ext-curl + libcurl4)" >&2
    exit 1
fi

if ! php -r 'exit(extension_loaded("curl") ? 0 : 1);'; then
    echo "FATAL: PHP extension curl must be loaded" >&2
    exit 1
fi

if command -v file >/dev/null 2>&1; then
    GOSU_FILE="$(file -b /usr/local/bin/gosu)"
    case "$GOSU_FILE" in
        *x86-64*|*AMD64*)
            ;;
        *)
            echo "FATAL: gosu binary does not look like amd64: $GOSU_FILE" >&2
            exit 1
            ;;
    esac
fi

for forbidden_dev in libc6-dev linux-libc-dev libc-dev-bin; do
    if dpkg -s "$forbidden_dev" >/dev/null 2>&1; then
        echo "FATAL: build dev package must not be in php-runtime: $forbidden_dev" >&2
        exit 1
    fi
done

echo "OK: build architecture amd64, PHP 64-bit, php-fpm present, extensions and gosu verified"