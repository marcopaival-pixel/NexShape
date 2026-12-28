# syntax=docker/dockerfile:1

# NexShape — imagem de produção (PHP-FPM + artefatos Vite + vendor otimizado)
# Contexto de build: raiz do monorepo (.. a partir de docker/)
# Releases: OPcache validate_timestamps=0 exige imagem nova por deploy (ver 99-nexshape.ini).

ARG PHP_VERSION=8.2
ARG NEXSHAPE_BUILD_VERSION=unknown

FROM node:20-bookworm-slim AS frontend
ARG NEXSHAPE_BUILD_VERSION
ENV NODE_OPTIONS="--max-old-space-size=2048"
WORKDIR /build
COPY backend/package.json backend/package-lock.json ./
RUN --mount=type=cache,target=/root/.npm,sharing=locked \
    npm ci --ignore-scripts --prefer-offline --no-audit --no-fund
COPY backend/resources ./resources
COPY backend/public ./public
COPY backend/vite.config.js backend/postcss.config.js backend/tailwind.config.js ./
RUN --mount=type=cache,target=/root/.npm,sharing=locked \
    npm run build \
    && rm -rf node_modules

FROM composer:2 AS vendor
ARG NEXSHAPE_BUILD_VERSION
WORKDIR /app
ENV COMPOSER_ALLOW_SUPERUSER=1
RUN apt-get update && apt-get install -y --no-install-recommends \
    libzip-dev unzip git \
    && docker-php-ext-install zip \
    && rm -rf /var/lib/apt/lists/*
COPY backend/composer.json backend/composer.lock ./
RUN --mount=type=cache,target=/tmp/composer-cache,sharing=locked \
    COMPOSER_CACHE_DIR=/tmp/composer-cache composer install \
    --no-dev \
    --no-interaction \
    --no-ansi \
    --no-scripts \
    --prefer-dist
COPY backend ./
COPY --from=frontend /build/public/build ./public/build
RUN --mount=type=cache,target=/tmp/composer-cache,sharing=locked \
    COMPOSER_CACHE_DIR=/tmp/composer-cache composer install \
    --no-dev \
    --no-interaction \
    --no-ansi \
    --prefer-dist \
    --optimize-autoloader \
    && rm -rf node_modules tests .phpunit.result.cache

FROM php:${PHP_VERSION}-fpm-bookworm AS php-runtime
ARG NEXSHAPE_BUILD_VERSION

LABEL org.opencontainers.image.title="NexShape PHP" \
      org.opencontainers.image.description="Laravel NexShape — PHP-FPM (produção)" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}"

ENV NEXSHAPE_BUILD_VERSION="${NEXSHAPE_BUILD_VERSION}"

RUN apt-get update && apt-get install -y --no-install-recommends \
    gosu \
    curl \
    ca-certificates \
    libcurl4-openssl-dev \
    libpng-dev \
    libjpeg62-turbo-dev \
    libfreetype6-dev \
    libzip-dev \
    libxml2-dev \
    libonig-dev \
    libicu-dev \
    default-mysql-client \
    && docker-php-ext-configure gd --with-freetype --with-jpeg \
    && docker-php-ext-install -j"$(nproc)" \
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
        zip \
    && pecl install redis \
    && docker-php-ext-enable redis \
    && rm -rf /var/lib/apt/lists/*

COPY docker/production/php/conf.d/ /usr/local/etc/php/conf.d/
COPY docker/production/php/php-fpm.d/zz-docker.conf /usr/local/etc/php-fpm.d/zz-docker.conf
COPY docker/production/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh

WORKDIR /var/www/html

COPY --from=vendor --chown=www-data:www-data /app /var/www/html

RUN mkdir -p storage/framework/{cache,sessions,views,testing} storage/logs bootstrap/cache \
    && chown -R www-data:www-data storage bootstrap/cache

USER root

EXPOSE 9000

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["php-fpm", "-F"]

FROM nginx:1.27-alpine AS nginx-runtime
ARG NEXSHAPE_BUILD_VERSION
LABEL org.opencontainers.image.title="NexShape Web" \
      org.opencontainers.image.description="Nginx — NexShape Laravel public" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}"
COPY docker/production/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=vendor /app/public /var/www/html/public
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
    CMD wget -qO- http://127.0.0.1/up >/dev/null 2>&1 || exit 1