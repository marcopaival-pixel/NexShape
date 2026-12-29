#!/bin/sh
set -eu
# Extensões PHP alinhadas ao composer.lock / Laravel 12 (build vendor + runtime FPM).
# $PHPIZE_DEPS: necessário para pecl redis após docker-php-ext-install limpar build deps.

BUILD_PKGS="
    libcurl4-openssl-dev
    libpng-dev
    libjpeg62-turbo-dev
    libfreetype6-dev
    libzip-dev
    libxml2-dev
    libonig-dev
    libicu-dev
"

# Bibliotecas de runtime exigidas pelas extensões após remoção dos pacotes -dev (varia bookworm vs trixie).
. /etc/os-release 2>/dev/null || VERSION_CODENAME=bookworm
case "${VERSION_CODENAME:-bookworm}" in
    trixie)
        ICU_RUNTIME=libicu76
        ZIP_RUNTIME=libzip5
        ;;
    bookworm|*)
        ICU_RUNTIME=libicu72
        ZIP_RUNTIME=libzip4
        ;;
esac

RUNTIME_PKGS="
    libcurl4
    libpng16-16
    libjpeg62-turbo
    libfreetype6
    ${ZIP_RUNTIME}
    libxml2
    libonig5
    ${ICU_RUNTIME}
"

REQUIRED_EXTENSIONS="bcmath curl exif fileinfo gd intl mbstring opcache pcntl pdo_mysql redis xml zip"

apt_get_purge_if_installed() {
    # Purge only packages in "install ok installed" state; absent packages are skipped.
    to_purge=""
    for pkg in "$@"; do
        [ -n "$pkg" ] || continue
        status="$(dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null || true)"
        case "$status" in
            'install ok installed'|'install ok installed'*)
                to_purge="$to_purge $pkg"
                ;;
        esac
    done
    if [ -n "${to_purge# }" ]; then
        # shellcheck disable=SC2086
        apt-get purge -y $to_purge
    fi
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
    # shellcheck disable=SC2044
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

verify_forbidden_dev_absent() {
    for forbidden in libc6-dev linux-libc-dev libc-dev-bin libcrypt-dev; do
        status="$(dpkg-query -W -f='${Status}' "$forbidden" 2>/dev/null || true)"
        case "$status" in
            'install ok installed'|'install ok installed'*)
                echo "FATAL: forbidden dev package still installed: $forbidden" >&2
                exit 1
                ;;
        esac
    done
}

apt-get update
apt-get install -y --no-install-recommends \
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
    xml \
    zip

pecl install redis
docker-php-ext-enable redis

# Remove toolchain e -dev da imagem final (vendor stage não usa este script com purge).
if [ "${NEXSHAPE_PURGE_PHP_BUILD_DEPS:-0}" = "1" ]; then
    apt-get install -y --no-install-recommends $RUNTIME_PKGS

    # PHPIZE_DEPS is a space-separated package list from the base image.
  # shellcheck disable=SC2086
    apt_get_purge_if_installed $BUILD_PKGS ${PHPIZE_DEPS:-}
    apt_get_purge_if_installed libc6-dev libc-dev-bin linux-libc-dev libcrypt-dev

    apt-get autoremove -y

    verify_php_extensions
    verify_libcurl_runtime
    verify_php_ldd
    verify_forbidden_dev_absent
fi

rm -rf /var/lib/apt/lists/*