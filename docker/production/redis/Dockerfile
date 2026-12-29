# syntax=docker/dockerfile:1
#
# NexShape — Redis 7 (produção) endurecido para política Strict (Coolify).
# Base oficial redis:7-alpine (Redis 7.4.x, Alpine 3.22); não altera dados em /data (AOF).
#
# Mitigação: apk upgrade nos repositórios Alpine v3.22 (stable apenas) para zlib, busybox, openssl.
# Não usa repositório edge nem imagem não-oficial.

ARG REDIS_IMAGE=redis
ARG REDIS_TAG=7-alpine
# Digest homologado em 2026-12-29 (Redis 7.4.12, Alpine 3.22.8). Atualize apenas após re-scan.
ARG REDIS_DIGEST=sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe

FROM ${REDIS_IMAGE}:${REDIS_TAG}@${REDIS_DIGEST}

LABEL org.opencontainers.image.title="NexShape Redis" \
      org.opencontainers.image.description="Redis 7 Alpine — apk security upgrade, auth via compose" \
      org.opencontainers.image.source="https://github.com/redis/docker-library-redis" \
      org.opencontainers.image.vendor="NexShape / PaivaTech" \
      nexshape.hardening="alpine-apk-upgrade-v3.22-stable"

USER root

# Pacotes corrigidos (scanner): zlib 1.4-r0, busybox 1.37.0-r24, libcrypto3/libssl3 3.5.10-r0.
RUN apk upgrade --no-cache

USER redis

# Preserva entrypoint/CMD oficial (redis-server). Auth, AOF e healthcheck configurados no compose.