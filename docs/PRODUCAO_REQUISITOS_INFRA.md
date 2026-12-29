# Requisitos de infraestrutura — NexShape produção

## Serviços Compose

| Serviço | CPU/RAM orientativa (steady) | Disco |
|---------|------------------------------|-------|
| `web` (Nginx) | 0.1 CPU / 64 MB | Imagem ~50 MB |
| `php` (FPM) | 0.5–2 CPU / 512 MB–1 GB | Imagem ~400–600 MB |
| `queue` | 0.25–1 CPU / 256–512 MB | Mesma imagem PHP |
| `scheduler` | 0.1 CPU / 128 MB | Mesma imagem PHP |
| `reverb` | 0.1–0.5 CPU / 128–256 MB | Mesma imagem PHP |
| `mysql` | 1 CPU / 1–2 GB | Volume `nexshape-mysql` (cresce com BD) |
| `redis` | 0.25 CPU / 256 MB | Volume AOF |

## Build (pico)

- **Node `npm run build`:** 1.5–2.5 GB RAM com `NODE_OPTIONS=--max-old-space-size=2048` (Dockerfile).
- **Composer:** ~512 MB RAM.
- BuildKit cache (`type=cache`, GHA `cache-to: gha`) reduz tempo em deploys seguintes.

## Rede e portas públicas

| Expõe à internet | Serviço |
|------------------|---------|
| Sim (via Traefik) | `web:80`, opcional `reverb:8080` (WSS) |
| Não | `php:9000`, `mysql`, `redis` |

## Releases imutáveis

- `NEXSHAPE_IMAGE_TAG` + labels `org.opencontainers.image.version`.
- OPcache `validate_timestamps=0` → **obrigatório** rebuild + recreate em cada release de código.
- Variável em runtime: `NEXSHAPE_BUILD_VERSION` (eco do tag/SHA).

## Alternativa CI/CD

Workflow `.github/workflows/docker-production.yml` publica em GHCR por commit `main`. No Coolify:

```env
NEXSHAPE_IMAGE_TAG=<sha>
NEXSHAPE_PHP_IMAGE=ghcr.io/<org>/<repo>/nexshape-php:<sha>
NEXSHAPE_WEB_IMAGE=ghcr.io/<org>/<repo>/nexshape-web:<sha>
NEXSHAPE_MYSQL_IMAGE=ghcr.io/<org>/<repo>/nexshape-mysql:<sha>
NEXSHAPE_PULL_POLICY=always
```

Desativar rebuild local se imagens forem puxadas do registry. O workflow `.github/workflows/docker-production.yml` publica **PHP, Web e MySQL** no GHCR por push em `main` (não substitui deploy Coolify sem webhook/manual).