# Deploy NexShape no Coolify (pós-remediação MySQL)

## Configuração do recurso

| Campo | Valor |
|-------|--------|
| Base directory | `docker` |
| Compose file | `compose.production.yaml` |
| Branch | `main` (após merge aprovado) |
| Serviço público | `web:80` |
| Política de segurança | **Strict** (manter) |

## Builds no Compose

Coolify deve compilar **três** contextos:

| Serviço | Dockerfile | Imagem padrão |
|---------|------------|---------------|
| `php` | `docker/production/Dockerfile` (`php-runtime`) | `nexshape-production-php:$TAG` |
| `web` | idem (`nginx-runtime`) | `nexshape-production-web:$TAG` |
| `mysql` | `docker/mysql/Dockerfile.production` | `nexshape-production-mysql:$TAG` |

`queue`, `scheduler`, `reverb` reutilizam `NEXSHAPE_PHP_IMAGE` (sem build duplicado).

## Variáveis relevantes

| Variável | Uso |
|----------|-----|
| `NEXSHAPE_IMAGE_TAG` | Tag única do release (SHA recomendado) |
| `NEXSHAPE_MYSQL_IMAGE` | Override da imagem MySQL publicada |
| `MYSQL_BASE_DIGEST` | Digest da base `mysql:8.4` (default no Dockerfile) |
| `PHP_CLI_BASE_DIGEST` / `PHP_FPM_BASE_DIGEST` | Bases `php:8.3-*-trixie` **amd64** (obrigatório separar; ver `docs/security/DOCKER_AMD64_REMEDIATION.md`) |
| `NEXSHAPE_PULL_POLICY` | `build` (padrão) ou `always` com imagens GHCR |
| `NEXSHAPE_MYSQL_IMAGE` | Ex.: `ghcr.io/<org>/<repo>/nexshape-mysql:<sha>` após CI |

### Opção GHCR (sem build MySQL na VPS)

Após push em `main`, o workflow publica `nexshape-mysql:<sha>`. No Coolify:

```env
NEXSHAPE_IMAGE_TAG=<sha-do-commit>
NEXSHAPE_PULL_POLICY=always
NEXSHAPE_PHP_IMAGE=ghcr.io/<org>/<repo>/nexshape-php:<sha>
NEXSHAPE_WEB_IMAGE=ghcr.io/<org>/<repo>/nexshape-web:<sha>
NEXSHAPE_MYSQL_IMAGE=ghcr.io/<org>/<repo>/nexshape-mysql:<sha>
```

Remova ou ignore o `build:` do serviço `mysql` apenas se usar imagem pré-buildada (variável `image` sobrescreve).

Segredos obrigatórios: `APP_KEY`, `DB_PASSWORD`, `MYSQL_ROOT_PASSWORD`, `REDIS_PASSWORD` — ver `docs/COOLIFY_VARIAVEIS_CHECKLIST.md`.

## Checklist pós-deploy

1. Scanner de segurança Coolify: sem bloqueios.
2. `docker compose ps` — todos healthy.
3. `php` container: `php artisan migrate --force` apenas se `RUN_MIGRATIONS=true` planejado.
4. Login web, uma rota API autenticada, job de fila (opcional: `queue:work` log).
5. Reverb: somente se `BROADCAST_CONNECTION=reverb`.

## Domínio

`https://nexshape.paivatech.com.br` — TLS no proxy Coolify/Traefik.

## Documentação relacionada

- `docs/DOCKER_PRODUCAO_COOLIFY.md` — arquitetura geral  
- `docs/security/SECURITY_REMEDIATION.md` — backup e riscos  
- `docs/deploy/ROLLBACK.md`