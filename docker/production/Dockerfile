# syntax=docker/dockerfile:1

# NexShape — imagem de produção (PHP-FPM + artefatos Vite + vendor otimizado)
# Contexto de build: raiz do monorepo (.. a partir de docker/)
# Releases: OPcache validate_timestamps=0 exige imagem nova por deploy (ver 99-nexshape.ini).

ARG PHP_VERSION=8.3
ARG PHP_DISTRO=trixie
ARG NEXSHAPE_BUILD_VERSION=unknown
# Digests homologados em 2026-12-29 (PHP 8.3.38, Debian trixie, linux/amd64). CLI ≠ FPM — nunca reutilizar o mesmo digest.
# O digest 4292250d… era FPM linux/386 (InvalidBaseImagePlatform na VPS x86_64). Atualize via docker/production/resolve-php-base-digests.sh
ARG PHP_CLI_DIGEST=sha256:404024f3b9952e3c418a634d2f0b37c188af32920fd6a2ecd5ea305c62a2b34a
ARG PHP_FPM_DIGEST=sha256:e3bfbde2c74c0c75cf80ef90c1a6d4b7c7f782fd93e8a727435a20e9de2c1883
ARG NGINX_IMAGE=nginx
ARG NGINX_TAG=stable-alpine
# Digest homologado em 2026-12-29 (nginx 1.30.9, Alpine 3.24.4). Substitui 1.27-alpine / Alpine 3.21 EOL.
ARG NGINX_DIGEST=sha256:83cc137be6094da4a311e2882a048eb15d463ff06250f4c05dd611d27468bdce

ARG GOSU_VERSION=1.17
# >= 1.26.12 corrige GO-2026-7051/7052/7037 e demais stdlib reportadas pelo scanner.
ARG GO_IMAGE=golang:1.26-bookworm

FROM ${GO_IMAGE} AS gosu-builder
ARG GOSU_VERSION
ARG TARGETARCH
RUN --mount=type=cache,target=/go/pkg/mod \
    --mount=type=cache,target=/root/.cache/go-build \
    apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates git \
    && git clone --depth 1 --branch "${GOSU_VERSION}" https://github.com/tianon/gosu.git /src/gosu \
    && cd /src/gosu \
    && go get github.com/moby/sys/user@v0.4.1 \
    && go mod tidy \
    && CGO_ENABLED=0 GOOS=linux GOARCH="${TARGETARCH}" go build -trimpath -ldflags="-s -w" -o /out/gosu .

FROM node:20-bookworm-slim AS frontend
ARG NEXSHAPE_BUILD_VERSION
ARG VITE_BROADCAST_CONNECTION=reverb
ARG VITE_REVERB_APP_KEY=""
ARG VITE_REVERB_HOST=""
ARG VITE_REVERB_PORT=""
ARG VITE_REVERB_SCHEME=""
ENV NODE_OPTIONS="--max-old-space-size=2048" \
    VITE_BROADCAST_CONNECTION="${VITE_BROADCAST_CONNECTION}" \
    VITE_REVERB_APP_KEY="${VITE_REVERB_APP_KEY}" \
    VITE_REVERB_HOST="${VITE_REVERB_HOST}" \
    VITE_REVERB_PORT="${VITE_REVERB_PORT}" \
    VITE_REVERB_SCHEME="${VITE_REVERB_SCHEME}"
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
FROM php:${PHP_VERSION}-cli-${PHP_DISTRO}@${PHP_CLI_DIGEST} AS vendor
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

FROM php:${PHP_VERSION}-fpm-${PHP_DISTRO}@${PHP_FPM_DIGEST} AS php-runtime
ARG NEXSHAPE_BUILD_VERSION

LABEL org.opencontainers.image.title="NexShape PHP" \
      org.opencontainers.image.description="Laravel NexShape — PHP-FPM (produção)" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}" \
      nexshape.hardening="trixie-amd64-cli-fpm-digest,apt-upgrade,gosu-rebuild,php-ext-no-dev-runtime,curl-cli-removed"

ENV NEXSHAPE_BUILD_VERSION="${NEXSHAPE_BUILD_VERSION}"

COPY --from=gosu-builder /out/gosu /usr/local/bin/gosu
RUN chmod 0755 /usr/local/bin/gosu

COPY docker/production/install-php-extensions.sh /tmp/install-php-extensions.sh
RUN chmod +x /tmp/install-php-extensions.sh \
    && apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && apt-get install -y --no-install-recommends ca-certificates default-mysql-client \
    && NEXSHAPE_PURGE_PHP_BUILD_DEPS=1 /tmp/install-php-extensions.sh \
    && rm /tmp/install-php-extensions.sh \
    && apt-get purge -y curl \
    && if command -v curl >/dev/null 2>&1; then echo "FATAL: curl CLI must not be in php-runtime" >&2; exit 1; fi \
    && php -r 'if (!extension_loaded("curl")) { fwrite(STDERR, "FATAL: ext-curl missing after curl CLI purge\n"); exit(1); }' \
    && php -r '$v=curl_version(); if (!is_array($v) || empty($v["version"])) { fwrite(STDERR, "FATAL: libcurl unavailable\n"); exit(1); }' \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

COPY docker/production/php/conf.d/ /usr/local/etc/php/conf.d/
COPY docker/production/php/php-fpm.d/zz-docker.conf /usr/local/etc/php-fpm.d/zz-docker.conf
COPY docker/production/php/php-fpm.d/zzz-nexshape-fpm-logging.conf /usr/local/etc/php-fpm.d/zzz-nexshape-fpm-logging.conf
COPY docker/production/docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
# 0755 explícito: chmod +x em COPY 0600 (Windows) deixa 0711 — www-data não lê scripts via gosu.
RUN chmod 0755 /usr/local/bin/docker-entrypoint.sh

WORKDIR /var/www/html

COPY --from=vendor --chown=www-data:www-data /app /var/www/html

RUN mkdir -p storage/framework/{cache,sessions,views,testing} storage/logs bootstrap/cache \
    && chown -R www-data:www-data storage bootstrap/cache

COPY docker/production/validate-build-arch.sh /usr/local/bin/nexshape-validate-build-arch.sh
COPY docker/production/validate-entrypoint-permissions.sh /usr/local/bin/nexshape-validate-entrypoint-permissions.sh
COPY docker/production/php-fpm-opcache-probe.php /var/www/html/storage/framework/nexshape-opcache-probe.php
COPY docker/production/validate-php-fpm-runtime.sh /usr/local/bin/nexshape-validate-php-fpm-runtime.sh
COPY docker/production/nexshape-validate-test-app-key.sh /usr/local/bin/nexshape-validate-test-app-key.sh
COPY docker/production/nexshape-php-fpm-fcgi-ping.php /usr/local/bin/nexshape-php-fpm-fcgi-ping.php
COPY docker/production/nexshape-fcgi-ping.sh /usr/local/bin/nexshape-fcgi-ping.sh
COPY docker/production/nexshape-rotate-php-fpm-logs.sh /usr/local/bin/nexshape-rotate-php-fpm-logs.sh
RUN chown www-data:www-data /var/www/html/storage/framework/nexshape-opcache-probe.php \
    && chmod 0640 /var/www/html/storage/framework/nexshape-opcache-probe.php
RUN chmod 0755 /usr/local/bin/nexshape-validate-build-arch.sh /usr/local/bin/nexshape-validate-entrypoint-permissions.sh \
    /usr/local/bin/nexshape-validate-php-fpm-runtime.sh /usr/local/bin/nexshape-validate-test-app-key.sh \
    /usr/local/bin/nexshape-php-fpm-fcgi-ping.php /usr/local/bin/nexshape-fcgi-ping.sh \
    /usr/local/bin/nexshape-rotate-php-fpm-logs.sh \
    && apt-get update \
    && apt-get install -y --no-install-recommends file libfcgi-bin \
    && nexshape-validate-build-arch.sh \
    && nexshape-validate-entrypoint-permissions.sh \
    && nexshape-validate-php-fpm-runtime.sh \
    && apt-get purge -y file \
    && apt-get autoremove -y \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && chmod 0755 /usr/local/bin/docker-entrypoint.sh

USER root

EXPOSE 9000

ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["php-fpm", "-F"]

FROM ${NGINX_IMAGE}:${NGINX_TAG}@${NGINX_DIGEST} AS nginx-runtime
ARG NEXSHAPE_BUILD_VERSION
LABEL org.opencontainers.image.title="NexShape Web" \
      org.opencontainers.image.description="Nginx stable — NexShape Laravel public" \
      org.opencontainers.image.version="${NEXSHAPE_BUILD_VERSION}" \
      nexshape.hardening="stable-alpine-digest,apk-upgrade,curl-removed"

# Atualiza OpenSSL, zlib, busybox, brotli, libxslt (pacotes Alpine corrigidos nos repositórios 3.24).
# cURL/libcurl não são usados em runtime (healthcheck: busybox wget em /up); remove 15 High do Grype.
USER root
RUN apk upgrade --no-cache \
    && apk del --no-cache curl \
    && rm -rf /var/cache/apk/* /tmp/*

COPY docker/production/nginx/default.conf /etc/nginx/conf.d/default.conf
COPY --from=vendor /app/public /var/www/html/public
EXPOSE 80
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
    CMD wget -qO- http://127.0.0.1/up >/dev/null 2>&1 || exit 1