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
    apt-get purge -y $BUILD_PKGS ${PHPIZE_DEPS:-} 2>/dev/null || true
    # Headers/toolchain often remain after PHPIZE_DEPS purge (redis PECL); not needed at runtime.
    apt-get purge -y \
        libc6-dev \
        libc-dev-bin \
        linux-libc-dev \
        libcrypt-dev \
        2>/dev/null || true
    apt-get autoremove -y
fi

rm -rf /var/lib/apt/lists/*