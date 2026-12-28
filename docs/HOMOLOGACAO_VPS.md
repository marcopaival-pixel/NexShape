# Homologação da stack Docker na VPS (Hostinger + Coolify)

Procedimento **não destrutivo** para validar build e runtime antes de tráfego de produção.

## Pré-requisitos

| Recurso | Mínimo | Recomendado |
|---------|--------|-------------|
| RAM | 4 GB | 8 GB (build `npm run build` na VPS) |
| CPU | 2 vCPU | 4 vCPU |
| Disco | 40 GB SSD | 80 GB+ |
| SO | Ubuntu 22.04/24.04 | 24.04 LTS |
| Coolify | 4.7.x | 4.7.13+ |

Ver [PRODUCAO_REQUISITOS_INFRA.md](./PRODUCAO_REQUISITOS_INFRA.md).

## 1. Recurso Coolify (homolog)

| Campo | Valor |
|-------|--------|
| Branch | `main` (ou branch de homolog) |
| Base directory | `docker` |
| Compose | `compose.production.yaml` |
| Domínio | ex. `nexshape-hml.paivatech.com.br` |
| Serviço público | `web:80` |

Cadastrar variáveis de `docker/env.production.example` + secrets (`APP_KEY`, senhas DB/Redis).

Opcional CI: `NEXSHAPE_IMAGE_TAG=<git-sha>`, `NEXSHAPE_PHP_IMAGE=ghcr.io/.../nexshape-php:<sha>`, `NEXSHAPE_PULL_POLICY=always`.

## 2. Primeiro deploy

1. Deploy sem `RUN_MIGRATIONS=true` até confirmar conectividade.
2. `docker compose exec php php artisan migrate --force` (manual) **ou** um deploy com `RUN_MIGRATIONS=true` só no `php`.
3. Verificar:
   - `GET /up` → 200
   - `GET /api/v1/health` → JSON saudável
   - Logs `queue` / `scheduler` / `reverb` sem erro fatal
   - `php artisan nexshape:worker-healthcheck queue` dentro do container queue → exit 0 após ~30s

## 3. Build na VPS vs CI

| Modo | Quando usar |
|------|-------------|
| Build no Coolify | Simples; pico RAM no `npm run build` |
| Imagens GHCR (workflow `docker-production.yml`) | VPS fraca; builds reproduzíveis por SHA |

## 4. Rollback de homolog

1. Coolify → deploy commit anterior.
2. Definir `NEXSHAPE_IMAGE_TAG` / imagens GHCR do commit anterior.
3. Recriar containers `php`, `queue`, `scheduler`, `reverb`, `web` (mesma tag em todos os serviços PHP).
4. Não executar `migrate:rollback` sem plano; restaurar dump se necessário.

## 5. Evidências a capturar (checklist)

- [ ] Screenshot Coolify “Running” + healthchecks verdes
- [ ] Saída `docker compose config` (sem secrets)
- [ ] `curl -I https://<host>/up`
- [ ] Login admin + smoke MP sandbox (se aplicável)
- [ ] Tamanho imagem `docker image ls` após build

**Nota:** Homologação na VPS **não** substitui validação em produção real ([matriz](./PRODUCAO_PENDENCIAS_MATRIZ.md)).