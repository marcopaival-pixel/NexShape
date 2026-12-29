#!/bin/sh
# Extensões PHP NexShape — estágio Alpine (vendor CLI + runtime FPM). Alinhado ao composer.lock / Laravel 12.
set -eu

# 1 = instalar pdo_sqlite via NexShape (sqlite-dev/sqlite-libs APK). 0 = omitir camada NexShape
# apenas — a imagem oficial php:*-alpine permanece ligada a libsqlite3.so.0 (ver SECURITY_FINAL_BLOCKERS §2).
NEXSHAPE_ALPINE_SQLITE="${NEXSHAPE_ALPINE_SQLITE:-1}"

BUILD_PKGS="
    freetype-dev
    libjpeg-turbo-dev
    libpng-dev
    libzip-dev
    libxml2-dev
    oniguruma-dev
    icu-dev
    curl-dev
"

RUNTIME_PKGS="
    freetype
    libjpeg-turbo
    libpng
    libzip
    libxml2
    oniguruma
    icu-libs
    libcurl
"

if [ "$NEXSHAPE_ALPINE_SQLITE" != "0" ]; then
    BUILD_PKGS="$BUILD_PKGS
    sqlite-dev"
    RUNTIME_PKGS="$RUNTIME_PKGS
    sqlite-libs"
fi

# Mesmo conjunto verificado no Debian; pdo_sqlite opcional quando NEXSHAPE_ALPINE_SQLITE=0.
REQUIRED_EXTENSIONS="bcmath curl dom exif fileinfo gd intl mbstring opcache pcntl pdo pdo_mysql redis simplexml sodium xml xmlreader xmlwriter zip"
if [ "$NEXSHAPE_ALPINE_SQLITE" != "0" ]; then
    REQUIRED_EXTENSIONS="$REQUIRED_EXTENSIONS pdo_sqlite"
fi

apk_purge_if_installed() {
    for pkg in "$@"; do
        [ -n "$pkg" ] || continue
        if apk info -e "$pkg" >/dev/null 2>&1; then
            apk del --no-cache "$pkg" || true
        fi
    done
}

verify_php_extensions() {
    modules="$(php -m | tr '[:upper:]' '[:lower:]')"
    for ext in $REQUIRED_EXTENSIONS; do
        case "$ext" in
            opcache)
                if ! printf '%s\n' "$modules" | grep -q opcache; then
                    echo "FATAL: missing PHP extension: opcache" >&2
                    exit 1
                fi
                ;;
            *)
                if ! printf '%s\n' "$modules" | grep -qx "$ext"; then
                    echo "FATAL: missing PHP extension: $ext" >&2
                    exit 1
                fi
                ;;
        esac
    done
    if ! php -m | tr '[:upper:]' '[:lower:]' | grep -qx mysqlnd; then
        echo "FATAL: missing PHP extension: mysqlnd" >&2
        exit 1
    fi
    if ! php -r 'exit(extension_loaded("openssl") ? 0 : 1);'; then
        echo "FATAL: missing PHP extension: openssl" >&2
        exit 1
    fi
}

verify_libcurl_runtime() {
    if ! php -r 'exit(extension_loaded("curl") ? 0 : 1);'; then
        echo "FATAL: PHP extension curl must be loaded after purge" >&2
        exit 1
    fi
    php -r '
        $v = curl_version();
        if (!is_array($v) || empty($v["version"])) {
            fwrite(STDERR, "FATAL: curl_version() failed\n");
            exit(1);
        }
    '
}

verify_php_ldd() {
    ext_dir="$(php -r 'echo ini_get("extension_dir");')"
    if [ ! -d "$ext_dir" ]; then
        echo "FATAL: PHP extension_dir missing: $ext_dir" >&2
        exit 1
    fi
    for so in "$ext_dir"/*.so; do
        [ -f "$so" ] || continue
        if ldd "$so" 2>/dev/null | grep -q 'not found'; then
            echo "FATAL: unresolved dynamic libraries for $so:" >&2
            ldd "$so" 2>&1 | grep 'not found' >&2 || true
            exit 1
        fi
    done
    if ldd "$(command -v php)" 2>/dev/null | grep -q 'not found'; then
        echo "FATAL: unresolved dynamic libraries for php binary" >&2
        exit 1
    fi
}

verify_forbidden_build_absent() {
    for forbidden in $PHPIZE_DEPS musl-dev gcc g++ make autoconf; do
        for pkg in $forbidden; do
            [ -n "$pkg" ] || continue
            if apk info -e "$pkg" >/dev/null 2>&1; then
                echo "FATAL: forbidden build package still installed: $pkg" >&2
                exit 1
            fi
        done
    done
}

# Variante 0: não remove SQLite upstream; valida apenas a camada NexShape.
verify_nosqlite_nexshape_layer() {
    if [ "$NEXSHAPE_ALPINE_SQLITE" != "0" ]; then
        return 0
    fi
    if apk info -e sqlite-dev >/dev/null 2>&1; then
        echo "FATAL: sqlite-dev must not remain when NEXSHAPE_ALPINE_SQLITE=0" >&2
        exit 1
    fi
    if apk info -e sqlite-libs >/dev/null 2>&1; then
        echo "NOTE: sqlite-libs present — expected from official PHP (ldd php → libsqlite3.so.0). Not scanner-mitigable via APK removal." >&2
    fi
    if php -m 2>/dev/null | tr '[:upper:]' '[:lower:]' | grep -qx sqlite3; then
        echo "NOTE: sqlite3 extension from upstream PHP build (--with-sqlite3)." >&2
    fi
    if php -m 2>/dev/null | tr '[:upper:]' '[:lower:]' | grep -qx pdo_sqlite; then
        echo "NOTE: pdo_sqlite may load from upstream build even when NexShape skips docker-php-ext-install pdo_sqlite." >&2
    fi
}

apk update
apk add --no-cache \
    ${PHPIZE_DEPS:-} \
    $BUILD_PKGS

docker-php-ext-configure gd --with-freetype --with-jpeg
EXT_INSTALL="bcmath curl exif fileinfo gd intl mbstring opcache pcntl pdo_mysql xml zip"
if [ "$NEXSHAPE_ALPINE_SQLITE" != "0" ]; then
    EXT_INSTALL="$EXT_INSTALL pdo_sqlite"
fi
# shellcheck disable=SC2086
docker-php-ext-install -j"$(nproc)" $EXT_INSTALL

pecl install redis
docker-php-ext-enable redis

if [ "${NEXSHAPE_PURGE_PHP_BUILD_DEPS:-0}" = "1" ]; then
    apk add --no-cache $RUNTIME_PKGS
    apk_purge_if_installed $BUILD_PKGS
    # shellcheck disable=SC2086
    apk_purge_if_installed $PHPIZE_DEPS

    verify_php_extensions
    verify_libcurl_runtime
    verify_php_ldd
    verify_forbidden_build_absent
    verify_nosqlite_nexshape_layer
fi

rm -rf /var/cache/apk/* /tmp/pear /tmp/package.xml