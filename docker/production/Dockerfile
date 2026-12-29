# syntax=docker/dockerfile:1

# NexShape — imagem de produção (PHP-FPM + artefatos Vite + vendor otimizado)
# Contexto de build: raiz do monorepo (.. a partir de docker/)
# Releases: OPcache validate_timestamps=0 exige imagem nova por deploy (ver 99-nexshape.ini).

ARG PHP_VERSION=8.3
ARG NEXSHAPE_BUILD_VERSION=unknown
# Digest homologado em 2026-12-29 (PHP 8.3.38, Debian bookworm). Atualize após re-scan Grype/Trivy.
ARG PHP_DIGEST=sha256:9fb1ae5da3e6593cf37d1194317f3334325f5fbd8f75f7c6d9dba6467e1ceba5
ARG NGINX_IMAGE=nginx
ARG NGINX_TAG=stable-alpine
# Digest homologado em 2026-12-29 (nginx 1.30.9, Alpine 3.24.4). Substitui 1.27-alpine / Alpine 3.21 EOL.
ARG NGINX_DIGEST=sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce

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

# composer:2 é Alpine (apk) — apt-get/docker-php-ext-install falham com exit 127.
FROM php:${PHP_VERSION}-cli-bookworm@${PHP_DIGEST} AS vendor
ARG NEXSHAPE_BUILD_VERSION
WORKDIR /app
ENV COMPOSER_ALLOW_SUPERUSER=1
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer
COPY docker/production/install-php-extensions.sh /tmp/install-php-extensions.sh
RUN chmod +x /tmp/install-php-extensions.sh \
    && apt-get update \
    && apt-get install -y --no-install-recommends git unzip \
    && /tmp/install-php-extensions.sh \
    && rm /tmp/install-php-extensions.sh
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
# package:discover (post-autoload-dump) boota o Blade; exige paths de storage (ausentes no git/CI).
RUN mkdir -p \
    storage/framework/cache/data \
    storage/framework/sessions \
    storage/framework/views \
    storage/framework/testing \
    storage/logs \
    bootstrap/cache
RUN --mount=type=cache,target=/tmp/composer-cache,sharing=locked \
    COMPOSER_CACHE_DIR=/tmp/composer-cache composer install \
    --no-dev \
    --no-interaction \
    --no-ansi \
    --prefer-dist \
    --optimize-autoloader \
    && rm -rf node_modules tests .phpunit.result.cache

FROM php:${PHP_VERSION}-fpm-bookworm@${PHP_DIGEST} AS php-runtime
ARG NEXSHAPE_BUILD_VERSION

LABEL org.opencontainers.image.title="NexShape PHP" \
      org.opencontainers.image.description="Laravel NexShape — PHP-FPM (produção)" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}" \
      nexshape.hardening="bookworm-digest,apt-upgrade,php-ext-no-dev-runtime"

ENV NEXSHAPE_BUILD_VERSION="${NEXSHAPE_BUILD_VERSION}"

COPY docker/production/install-php-extensions.sh /tmp/install-php-extensions.sh
RUN chmod +x /tmp/install-php-extensions.sh \
    && apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && apt-get install -y --no-install-recommends gosu curl ca-certificates default-mysql-client \
    && NEXSHAPE_PURGE_PHP_BUILD_DEPS=1 /tmp/install-php-extensions.sh \
    && rm /tmp/install-php-extensions.sh \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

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

FROM ${NGINX_IMAGE}:${NGINX_TAG}@${NGINX_DIGEST} AS nginx-runtime
ARG NEXSHAPE_BUILD_VERSION
LABEL org.opencontainers.image.title="NexShape Web" \
      org.opencontainers.image.description="Nginx stable — NexShape Laravel public" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}" \
      nexshape.hardening="stable-alpine-digest,apk-upgrade-v3.24"

# Atualiza OpenSSL, zlib, busybox, brotli, libxslt (pacotes Alpine corrigidos nos repositórios 3.24).
USER root
RUN apk upgrade --no-cache \
    && rm -rf /var/cache/apk/* /tmp/*

COPY docker/production/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=vendor /app/public /var/www/html/public
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
    CMD wget -qO- http://127.0.0.1/up >/dev/null 2>&1 || exit 1