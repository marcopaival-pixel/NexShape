#!/bin/sh
set -eu
# Extensões PHP alinhadas ao composer.lock / Laravel 11 (build vendor + runtime FPM).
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

# Bibliotecas de runtime exigidas pelas extensões após remoção dos pacotes -dev.
RUNTIME_PKGS="
    libcurl4
    libpng16-16
    libjpeg62-turbo
    libfreetype6
    libzip4
    libxml2
    libonig5
    libicu72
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
    apt-get autoremove -y
fi

rm -rf /var/lib/apt/lists/*