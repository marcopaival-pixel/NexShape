# Docker — NexShape

## Desenvolvimento local (Laravel Sail)

O ficheiro `compose.yaml` segue o template oficial do **Laravel Sail** (PHP **8.5**, MySQL **8.4**, Redis, Meilisearch, Mailpit, Selenium).

**Importante:** os paths do `compose.yaml` (`./vendor/laravel/sail`, volume `.:/var/www/html`) assumem execução a partir de **`backend/`** com Sail instalado:

```powershell
cd C:\Projetos\NexShape\backend
composer install
# Opcional: php artisan sail:install já copia compose; aqui usamos o do monorepo:
docker compose -f ..\docker\compose.yaml up -d
```

Ajuste variáveis em `backend/.env` (`DB_HOST=mysql`, `REDIS_HOST=redis`, etc.).

| Serviço | Uso dev |
|---------|---------|
| Meilisearch | Incluído no Sail; **não há uso no código Laravel** (sem Scout/Meilisearch). |
| Mailpit / Selenium / Xdebug | Apenas desenvolvimento |

Alternativa sem Docker: [docs/DESENVOLVIMENTO_LOCAL.md](../docs/DESENVOLVIMENTO_LOCAL.md).

## Produção (Coolify / VPS)

| Artefacto | Descrição |
|-----------|-----------|
| [compose.production.yaml](./compose.production.yaml) | Stack Nginx + PHP-FPM + MySQL + Redis + fila + scheduler |
| [production/Dockerfile](./production/Dockerfile) | Build multi-stage (Node + `php:8.3-*-trixie` CLI/FPM @ digest **amd64 separados** + Composer binário) |
| [mysql/Dockerfile.production](./mysql/Dockerfile.production) | MySQL 8.4 LTS endurecido (gosu, `microdnf update`, sem mysql-shell) — scanner Coolify Strict |
| [production/scan-production-images.sh](./production/scan-production-images.sh) | Syft + Grype nas quatro imagens (reprodução Strict na VPS) |
| [../docs/security/PRODUCTION_HARDENING_PHASE3.md](../docs/security/PRODUCTION_HARDENING_PHASE3.md) | Auditoria Fase 3 (cURL CLI, deps SO, MySQL/FIPS, Coolify) |
| [production/Dockerfile](./production/Dockerfile) | PHP 8.3 FPM + Nginx stable-alpine (`linux/amd64`, digests) — `docs/security/DOCKER_AMD64_REMEDIATION.md` |
| [../.dockerignore](../.dockerignore) | Contexto de build alinhado ao Git (exclui `vendor`, `.env`, caches `storage/`) |
| [env.production.example](./env.production.example) | Modelo de variáveis (Coolify ou `docker/.env.production`) |
| [../docs/COOLIFY_VARIAVEIS_CHECKLIST.md](../docs/COOLIFY_VARIAVEIS_CHECKLIST.md) | Checklist obrigatoriedade / consumidores |

Documentação operacional: [docs/DOCKER_PRODUCAO_COOLIFY.md](../docs/DOCKER_PRODUCAO_COOLIFY.md).

## Homologação staging 1 (isolada)

| Artefacto | Descrição |
|-----------|-----------|
| [compose.staging.yaml](./compose.staging.yaml) | Stack espelhada para C1–C15; rede/volumes/credenciais **exclusivos** |
| [compose.staging.network-internal.yaml](./compose.staging.network-internal.yaml) | Override VPS — `internal: true` na rede staging |
| [env.staging.example](./env.staging.example) | Modelo — copiar para `docker/.env.staging` |
| [staging/staging-ops.sh](./staging/staging-ops.sh) | `init`, `validate`, `validate-config`, `generate-env`, `rollback` |
| [staging/test-staging-ops.sh](./staging/test-staging-ops.sh) | Testes dos guards de isolamento |
| [../docs/security/STAGING_OPS_INIT.md](../docs/security/STAGING_OPS_INIT.md) | Inicialização administrativa (snapshot vs guards) |
| [../docs/security/STAGING_HOMOLOGATION_PLAN.md](../docs/security/STAGING_HOMOLOGATION_PLAN.md) | Plano executável |
| [../docs/security/PHP_FPM_EXIT_78.md](../docs/security/PHP_FPM_EXIT_78.md) | Exit 78 (`/proc/self/fd/2` após `gosu`) — causa raiz e validação |

Não substitui nem altera `compose.production.yaml`.