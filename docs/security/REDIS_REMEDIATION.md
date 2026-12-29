# Remediação Redis — política Strict (Coolify)

**Data:** 2026-12-29  
**Commit de referência (pré-push):** pendente de commit desta alteração  
**Compose:** `docker/compose.production.yaml`  
**Imagem anterior:** `redis:7-alpine` (sem rebuild de pacotes OS)

## Problema

Deploy bloqueado com **15** achados **High/Critical** (export Coolify: **43** linhas na imagem `redis:7-alpine`), pacotes Alpine 3.22 desatualizados na tag publicada:

| Pacote | Instalado (upstream) | Corrigido (`apk upgrade` v3.22 stable) |
|--------|----------------------|----------------------------------------|
| zlib | 1.3.2-r1 | 1.4-r0 |
| busybox | 1.37.0-r20 | 1.37.0-r24 |
| busybox-binsh | 1.37.0-r20 | 1.37.0-r24 |
| ssl_client | 1.37.0-r20 | 1.37.0-r24 |
| libcrypto3 | 3.5.9-r0 | 3.5.10-r0 |
| libssl3 | 3.5.9-r0 | 3.5.10-r0 |

**Base:** Redis **7.4.12**, Alpine **3.22.8**. Digest base: `sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe`.

## Solução (sem contornar scanner)

1. `docker/production/redis/Dockerfile` — `FROM redis:7-alpine@digest` + `apk upgrade --no-cache` (**somente** repositórios Alpine 3.22 stable; **sem** `edge`).
2. Compose — serviço `redis` com `build` e `NEXSHAPE_REDIS_IMAGE` (padrão `nexshape-production-redis:${NEXSHAPE_IMAGE_TAG}`), espelhando o padrão MySQL.

**Não** adotada imagem Debian (`redis:7-bookworm`): o `apk upgrade` resolve todos os achados com menor diferença de superfície e mantém a imagem oficial Alpine.

## Preservado (paridade com compose anterior)

- Entrypoint/CMD oficial (`redis-server`)
- `command`: AOF + `--requirepass` via `REDIS_PASSWORD`
- Volume `nexshape-redis:/data`
- Rede privada `nexshape` — **sem** `ports:` / exposição pública de 6379
- Healthcheck `redis-cli` + `REDIS_PASSWORD`
- Redis interno do Coolify: **não** alterado

## Compatibilidade Laravel

- **phpredis** no PHP (`REDIS_CLIENT=phpredis`)
- `SESSION_DRIVER`, `CACHE_STORE`, `QUEUE_CONNECTION` = `redis`
- Workers `queue:work redis` e Reverb inalterados no compose

## Evidências locais (2026-12-29)

Estação de desenvolvimento (Docker Desktop); **produção** só após scanner Coolify + healthchecks.

### Versões instaladas (`nexshape-production-redis:audit-test`)

```
zlib-1.4-r0
busybox-1.37.0-r24
libcrypto3-3.5.10-r0
libssl3-3.5.10-r0
busybox-binsh-1.37.0-r24
ssl_client-1.37.0-r24
Redis server v=7.4.12
```

### Trivy 0.77 (`--scanners vuln --severity HIGH,CRITICAL --ignore-unfixed`)

| Imagem | Alpine | HIGH+CRITICAL |
|--------|--------|---------------|
| `redis:7-alpine` | 3.22.8 | **13** |
| `nexshape-production-redis:audit-test` | 3.22.8 | **0** |

### Grype (`--only-fixed --fail-on high`)

```
No vulnerabilities found
```

### Funcional

- `PING` com senha OK
- `SET` / `GET` após `docker restart` (AOF) OK
- Utilizador de processo: `redis` (uid 999)

## Deploy Coolify (após aprovação do commit)

1. Definir `NEXSHAPE_IMAGE_TAG` (SHA curto).
2. Rebuild Compose — Coolify deve buildar **`redis`** além de `php`, `web` e `mysql`.
3. Aguardar scanner **Strict** — **0** altas/críticas em `nexshape-production-redis`.
4. Confirmar healthchecks (`php`, `queue`, `reverb`, `redis`).
5. Redeploy **sem** `docker compose down -v` (volume `nexshape-redis`).

## Rollback

- Fixar `NEXSHAPE_REDIS_IMAGE` para tag anterior ou reverter commit.
- **Não** apagar `nexshape-redis` sem backup.

## Exceções

Nenhuma. Sem ignore de CVE, sem relaxar Strict, sem mistura Alpine edge.