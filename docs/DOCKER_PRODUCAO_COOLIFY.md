# Produção Docker — NexShape no Coolify 4.7.x

Stack preparada para **Hostinger VPS Ubuntu 24.04** com **Coolify v4.7.13** (proxy Traefik gerenciado). Domínio proposto: `https://nexshape.paivatech.com.br` (DNS não alterado neste trabalho).

---

## Arquitetura

```mermaid
flowchart TB
  subgraph internet [Internet]
    User[Browser / App Android]
  end
  subgraph coolify [Coolify + Traefik]
    T[Traefik HTTPS]
  end
  subgraph stack [docker/compose.production.yaml]
    WEB[Nginx web :80]
    PHP[PHP-FPM php :9000]
    Q[queue worker]
    S[scheduler]
    MY[(MySQL)]
    RD[(Redis)]
  end
  User --> T --> WEB
  WEB -->|FastCGI| PHP
  PHP --> MY
  PHP --> RD
  Q --> MY
  Q --> RD
  S --> MY
  S --> RD
```

| Serviço | Imagem | Porta exposta ao host | Função |
|---------|--------|----------------------|--------|
| `web` | build `nginx-runtime` | **Não** (`expose: 80` apenas) | HTTP interno; TLS no Traefik |
| `php` | build `php-runtime` | Não | Laravel via PHP-FPM 8.2 |
| `queue` | mesmo build PHP | Não | `queue:work redis` (filas default,pdf,webhooks,ai) |
| `scheduler` | mesmo build PHP | Não | `schedule:work` (backups Spatie, créditos IA, Pulse, etc.) |
| `mysql` | `mysql:8.4` | **Não** | Dados persistentes |
| `redis` | `redis:7-alpine` | **Não** | Sessão, cache, filas |

**Excluído da produção:** Mailpit, Selenium, Xdebug, Meilisearch (sem referências no backend).

**Reverb / WebSocket:** padrão `BROADCAST_CONNECTION=log`; serviço Reverb não incluído. Ativar depois se o painel exigir tempo real.

---

## Campos exatos no Coolify (v4.7.13)

Crie um recurso **Docker Compose** apontando para este repositório.

| Campo Coolify | Valor |
|---------------|-------|
| **Git repository** | Repositório NexShape (branch abaixo) |
| **Branch** | `homologacao` ou `main` (após merge desta stack) |
| **Build pack** | **Docker Compose** |
| **Base directory** | `/` (raiz do monorepo) |
| **Docker Compose location** | `docker/compose.production.yaml` |
| **Domínio público** | `nexshape.paivatech.com.br` |
| **Serviço a publicar** | `web` |
| **Porta interna do serviço** | `80` |
| **HTTPS** | Ativado (Let's Encrypt via Coolify) |
| **Environment** | Variáveis de `docker/env.production.example` (painel Coolify) |
| **Compose env file** (opcional) | Montar `docker/.env.production` gerado no servidor |

### Variáveis obrigatórias mínimas (Coolify)

Defina no ambiente do **projeto Compose** (substituem `${...}` no compose):

- `DB_PASSWORD`, `MYSQL_ROOT_PASSWORD`, `REDIS_PASSWORD`
- `APP_KEY` (copiar do ambiente legado na migração)
- `APP_URL`, `APP_PUBLIC_URL`
- `MP_ACCESS_TOKEN`, `MP_WEBHOOK_SECRET` (pagamentos)
- `OMNI_WEBHOOK_SECRET` (se omnichannel ativo)
- `OPENAI_API_KEY` (IA)
- `MAIL_*` (SMTP)
- `PORTAL_CENTRAL_SSO_*`, `FINANCE_HUB_READ_TOKEN` conforme integrações ativas

Demais chaves: ver `backend/.env.example` e `docker/env.production.example`.

### Pós-deploy (uma vez ou por release)

1. **Migrations controladas** (nunca `migrate:fresh` / `db:wipe`):

   ```bash
   docker compose -f docker/compose.production.yaml exec php php artisan migrate --force
   ```

   Ou defina temporariamente `RUN_MIGRATIONS=true` só no serviço `php`, redeploy, volte para `false`.

2. `php artisan storage:link` — feito no entrypoint se necessário.
3. Smoke: `GET /up`, `GET /api/v1/health`, login admin, webhook MP sandbox.

---

## Migração de ambiente existente

1. **Backup** completo MySQL + `storage/` + export do `.env` atual (**APP_KEY**).
2. Restaurar dump no volume MySQL (`nexshape-mysql`) ou import via cliente no container.
3. Montar volume `nexshape-storage` com ficheiros de `storage/app` e uploads (`public/storage` via link).
4. Preencher `.env` no Coolify com **o mesmo** `APP_KEY`.
5. `php artisan migrate --force` apenas para pendências de schema.
6. Validar integrações: MP, SMTP, SSO Portal, Finance Hub, API mobile (`SANCTUM_*`, `APP_URL`).

---

## Backup

### Local (volumes Docker na VPS)

| Volume | Conteúdo |
|--------|----------|
| `nexshape-mysql` | Base `projetoacademia` |
| `nexshape-storage` | Uploads, PDFs locais, logs em `storage/` |
| `nexshape-redis` | Cache/filas (AOF; recuperável, mas backup opcional) |

Script sugerido no host (cron diário, **sem S3 por agora**):

```bash
#!/bin/bash
set -euo pipefail
STAMP=$(date +%Y%m%d-%H%M)
DEST=/var/backups/nexshape
mkdir -p "$DEST"
docker compose -f /caminho/NexShape/docker/compose.production.yaml exec -T mysql \
  mysqldump -u root -p"$MYSQL_ROOT_PASSWORD" --single-transaction projetoacademia \
  | gzip > "$DEST/db-$STAMP.sql.gz"
docker run --rm -v nexshape-production_nexshape-storage:/data -v "$DEST":/backup alpine \
  tar czf "/backup/storage-$STAMP.tar.gz" -C /data .
find "$DEST" -mtime +14 -delete
```

### Backup aplicacional (Spatie)

O agendador executa `backup:run` diariamente (`routes/console.php`). Com `BACKUP_DISK=local`, arquivos ficam em `storage/app`; para **S3 futuro**, configure `AWS_BACKUP_*` e `BACKUP_DISK=s3` sem alterar o compose.

Documentação relacionada: [DEPLOY_NEXSHAPE.md](./DEPLOY_NEXSHAPE.md) §8, [RTO_RPO_NEXSHAPE.md](./RTO_RPO_NEXSHAPE.md).

---

## Logs e saúde

- Logs: driver `json-file` com rotação nos serviços.
- Healthchecks: MySQL, Redis, PHP-FPM, Nginx (`/up`).
- `restart: unless-stopped` em todos os serviços.

---

## Validação local (homologação da stack)

Na raiz do monorepo, com Docker Desktop:

```powershell
copy docker\env.production.example docker\.env.production
# Preencher senhas e APP_KEY
docker compose -f docker/compose.production.yaml --env-file docker/.env.production config
docker compose -f docker/compose.production.yaml --env-file docker/.env.production build
```

Subida completa e testes HTTP dependem de secrets e migração — ver secção **Estado da validação** em [DOCKER_AUDITORIA_2026-12-28.md](./DOCKER_AUDITORIA_2026-12-28.md).

---

## Riscos e pendências de homologação

| Item | Risco / pendência |
|------|-------------------|
| Primeiro deploy | Build multi-stage ~5–10 min; falta de RAM na VPS pode OOM no `npm run build` |
| `schedule:work` | Requer Laravel 11+ (projeto usa ^11.31) — validar no container |
| OPcache `validate_timestamps=0` | Rebuild da imagem necessário a cada release de código |
| Coolify labels Traefik | Em geral o Coolify injeta rotas; não mapear `80:80` no host |
| Reverb / tempo real | Não incluído; feature com Echo no painel pode precisar serviço extra |
| Backup S3 | Preparado em `.env`; integração não configurada |

*Nenhum deploy foi executado nesta entrega.*