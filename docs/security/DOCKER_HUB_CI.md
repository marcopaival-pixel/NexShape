# Docker Hub vs GHCR no CI de produção

## Sintoma

No workflow **Docker Production Build**, o passo de build com `push: true` e a tag local `nexshape-php:ci-amd64` (sem prefixo de registry) fazia o buildx tentar publicar no **Docker Hub** como `library/nexshape-php`, resultando em `401 Unauthorized` quando não há credenciais configuradas.

## Correção (a partir desta release)

1. **Build + validação local:** `push: false`, saída `type=docker,dest=/tmp/nexshape-php-ci.tar`, tag apenas `nexshape-php:ci-amd64` para `validate-production-php-image.sh`.
2. **Publicação:** segundo passo com `push: true` e **somente** `steps.meta_php.outputs.tags` (GHCR: `ghcr.io/<repo>/nexshape-php:<sha>`).

## Homologação na VPS

A imagem de staging continua sendo construída **localmente** na VPS (`nexshape-production-php:alpine-<SHA7>`), não dependendo de Docker Hub. Falhas de publicação no Hub **não** dispensam falhas de build ou dos scripts de validação.

## Docker Hub (opcional futuro)

Para publicar no Hub seria necessário `docker/login-action` com `secrets.DOCKERHUB_*` e tags explícitas `docker.io/<org>/nexshape-php:...` — fora do escopo da release atual.