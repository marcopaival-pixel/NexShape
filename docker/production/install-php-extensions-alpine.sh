#!/bin/sh
# Extensões PHP NexShape — estágio Alpine (vendor CLI + runtime FPM). Alinhado ao composer.lock / Laravel 12.
set -eu

BUILD_PKGS="
    freetype-dev
    libjpeg-turbo-dev
    libpng-dev
    libzip-dev
    libxml2-dev
    oniguruma-dev
    icu-dev
    curl-dev
    sqlite-dev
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
    sqlite-libs
"

# Mesmo conjunto verificado no Debian + PDO SQLite (Laravel / testes).
REQUIRED_EXTENSIONS="bcmath curl dom exif fileinfo gd intl mbstring opcache pcntl pdo pdo_mysql pdo_sqlite redis simplexml sodium xml xmlreader xmlwriter zip"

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

apk update
apk add --no-cache \
    ${PHPIZE_DEPS:-} \
    $BUILD_PKGS

docker-php-ext-configure gd --with-freetype --with-jpeg
docker-php-ext-install -j"$(nproc)" \
    bcmath \
    curl \
    exif \
    fileinfo \
    gd \
    intl \
    mbstring \
    opcache \
    pcntl \
    pdo_mysql \
    pdo_sqlite \
    xml \
    zip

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
fi

rm -rf /var/cache/apk/* /tmp/pear /tmp/package.xml