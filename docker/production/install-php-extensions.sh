#!/bin/sh
set -eu
# Extensões PHP alinhadas ao composer.lock / Laravel 11 (build vendor + runtime FPM).
apt-get update
apt-get install -y --no-install-recommends \
    libcurl4-openssl-dev \
    libpng-dev \
    libjpeg62-turbo-dev \
    libfreetype6-dev \
    libzip-dev \
    libxml2-dev \
    libonig-dev \
    libicu-dev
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
rm -rf /var/lib/apt/lists/*