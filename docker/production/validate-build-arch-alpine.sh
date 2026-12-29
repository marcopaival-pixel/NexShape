#!/bin/sh
# Barreira de build php-runtime Alpine (linux/amd64, musl). Falha se arquitetura ou extensões estiverem incorretas.
set -eu

ARCH="$(uname -m)"
case "$ARCH" in
    x86_64|amd64) ;;
    *)
        echo "FATAL: uname -m is '$ARCH', expected x86_64/amd64" >&2
        exit 1
        ;;
esac

php -r 'if (PHP_INT_SIZE !== 8) { fwrite(STDERR, "FATAL: PHP is not 64-bit (PHP_INT_SIZE=" . PHP_INT_SIZE . ")\n"); exit(1); }'

if ! command -v php-fpm >/dev/null 2>&1; then
    echo "FATAL: php-fpm not found in PATH" >&2
    exit 1
fi

if ! php-fpm -t 2>&1; then
    echo "FATAL: php-fpm configuration test failed" >&2
    exit 1
fi

REQUIRED_RUNTIME_EXT="bcmath curl dom exif fileinfo gd intl mbstring pcntl pdo pdo_mysql redis simplexml sodium xml xmlreader xmlwriter zip"
if [ "${NEXSHAPE_ALPINE_SQLITE:-1}" != "0" ]; then
    REQUIRED_RUNTIME_EXT="$REQUIRED_RUNTIME_EXT pdo_sqlite"
fi
for ext in $REQUIRED_RUNTIME_EXT; do
    if ! php -m | tr '[:upper:]' '[:lower:]' | sed 's/^zend opcache$/opcache/' | grep -qx "$ext"; then
        echo "FATAL: missing PHP extension: $ext" >&2
        exit 1
    fi
done

if ! php -m | grep -qi opcache; then
    echo "FATAL: missing PHP extension: opcache" >&2
    exit 1
fi
if ! php -m | tr '[:upper:]' '[:lower:]' | grep -qx mysqlnd; then
    echo "FATAL: missing PHP extension: mysqlnd" >&2
    exit 1
fi

if ! gosu nobody true >/dev/null 2>&1; then
    echo "FATAL: gosu failed or wrong architecture" >&2
    exit 1
fi

if [ -x /usr/bin/curl ]; then
    echo "FATAL: /usr/bin/curl must not be present (ext-curl + libcurl .so only; Alpine libcurl bundles CLI)" >&2
    exit 1
fi

if ! php -r 'exit(extension_loaded("curl") ? 0 : 1);'; then
    echo "FATAL: PHP extension curl must be loaded" >&2
    exit 1
fi

if ! php -r 'exit(file_exists("vendor/laravel/framework/src/Illuminate/Foundation/Application.php") ? 0 : 1);'; then
    echo "FATAL: Laravel vendor tree missing in image" >&2
    exit 1
fi

laravel_ver="$(php -r 'require "vendor/autoload.php"; echo \Composer\InstalledVersions::getPrettyVersion("laravel/framework");' 2>/dev/null || true)"
case "$laravel_ver" in
    v12.78.0|12.78.0) ;;
    *)
        echo "FATAL: expected laravel/framework v12.78.0, got: ${laravel_ver:-unknown}" >&2
        exit 1
        ;;
esac

# Cliente SQL no container PHP (Spatie Backup / BackupController) — protocolo MySQL, não substitui servidor MySQL.
if ! command -v mysql >/dev/null 2>&1 || ! command -v mysqldump >/dev/null 2>&1; then
    echo "FATAL: mysql/mysqldump client required in php-runtime for admin backups" >&2
    exit 1
fi

ext_dir="$(php -r 'echo ini_get("extension_dir");')"
for so in "$ext_dir"/*.so; do
    [ -f "$so" ] || continue
    if ldd "$so" 2>/dev/null | grep -q 'not found'; then
        echo "FATAL: unresolved dynamic libraries for $so" >&2
        exit 1
    fi
done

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
else
    # Sem pacote `file` no runtime: validar magic ELF64 little-endian (x86-64).
    gosu_magic="$(od -An -tx1 -N4 /usr/local/bin/gosu 2>/dev/null | tr -d ' \n' || true)"
    case "$gosu_magic" in
        7f454c46)
            ;;
        *)
            echo "FATAL: gosu missing ELF magic (expected x86-64 static binary), got: ${gosu_magic:-empty}" >&2
            exit 1
            ;;
    esac
    gosu_class="$(od -An -tx1 -j4 -N1 /usr/local/bin/gosu 2>/dev/null | tr -d ' ' || true)"
    if [ "$gosu_class" != "02" ]; then
        echo "FATAL: gosu ELF class ${gosu_class:-?} (expected 02 for 64-bit)" >&2
        exit 1
    fi
fi

for forbidden in musl-dev gcc g++ make; do
    if apk info -e "$forbidden" >/dev/null 2>&1; then
        echo "FATAL: build toolchain must not be in php-runtime: $forbidden" >&2
        exit 1
    fi
done

# musl vs glibc: extensões PECL/docker-php-ext devem linkar libc.musl
if ldd "$(command -v php)" 2>/dev/null | grep -q 'libc.musl'; then
    :
elif ldd "$(command -v php)" 2>/dev/null | grep -q 'ld-linux-x86-64'; then
    echo "FATAL: php binary looks glibc-linked on Alpine image" >&2
    exit 1
fi

echo "OK: build architecture amd64, PHP 64-bit (musl), php-fpm present, extensions and gosu verified"