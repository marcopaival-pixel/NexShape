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
| `php` | build `php-runtime` | Não | Laravel via PHP-FPM **8.3** (Bookworm) |
| `queue` | imagem `NEXSHAPE_PHP_IMAGE` (sem `build`) | Não | `queue:work redis` (filas default,pdf,webhooks,ai) |
| `scheduler` | imagem `NEXSHAPE_PHP_IMAGE` | Não | `schedule:work` (backups Spatie, créditos IA, Pulse, etc.) |
| `reverb` | imagem `NEXSHAPE_PHP_IMAGE` | **Opcional público** (`expose: 8080`) | WebSocket (protocolo Pusher); ver [BROADCASTING_PRODUCAO.md](./BROADCASTING_PRODUCAO.md) |
| `mysql` | build `docker/mysql/Dockerfile.production` (base `mysql:8.4@digest`) | **Não** | Dados persistentes; ver [security/DOCKER_SECURITY_AUDIT.md](./security/DOCKER_SECURITY_AUDIT.md) |
| `redis` | build `docker/production/redis/Dockerfile` (base `redis:7-alpine@digest`) | **Não** | Sessão, cache, filas |

**Excluído da produção:** Mailpit, Selenium, Xdebug, Meilisearch (sem referências no backend).

**Reverb / WebSocket:** serviço `reverb` incluído; padrão `BROADCAST_CONNECTION=log` (sem tráfego WS até ativar). Chat mobile depende de Reverb + proxy WSS — [BROADCASTING_PRODUCAO.md](./BROADCASTING_PRODUCAO.md).

---

## Campos exatos no Coolify (v4.7.13)

Crie um recurso **Docker Compose** apontando para este repositório.

| Campo Coolify | Valor |
|---------------|-------|
| **Git repository** | Repositório NexShape (branch abaixo) |
| **Branch** | `main` |
| **Build pack** | **Docker Compose** |
| **Base directory** | `docker` |
| **Docker Compose location** | `compose.production.yaml` |
| **Domínio público** | `nexshape.paivatech.com.br` |
| **Serviço a publicar** | `web` |
| **Porta interna do serviço** | `80` |
| **HTTPS** | Ativado (Let's Encrypt via Coolify) |
| **Environment** | Ver checklist [COOLIFY_VARIAVEIS_CHECKLIST.md](./COOLIFY_VARIAVEIS_CHECKLIST.md) |
| **Compose env file** (opcional) | `docker/.env.production` (não versionado) |

As chaves referenciadas em `docker/compose.production.yaml` (anchor `x-laravel-environment`) são detectadas pelo Coolify para cadastro manual.

### Variáveis obrigatórias mínimas (Coolify)

- `APP_KEY`, `DB_PASSWORD`, `MYSQL_ROOT_PASSWORD`, `REDIS_PASSWORD`
- Produção: `APP_URL`, `APP_PUBLIC_URL`, SMTP, MP, IA conforme checklist completo.

### Pós-deploy (uma vez ou por release)

1. **Migrations controladas** (nunca `migrate:fresh` / `db:wipe`):

   ```bash
   docker compose -f docker/compose.production.yaml exec php php artisan migrate --force
   ```

   Ou defina temporariamente `RUN_MIGRATIONS=true` só no serviço `php`, redeploy, volte para `false`.

2. `php artisan storage:link` — feito no entrypoint se necessário.
3. Smoke: `GET /up`, `GET /api/v1/health`, login admin, webhook MP sandbox.

---

## Cache de configuração partilhado (`nexshape-bootstrap-cache`)

O serviço **`php`** executa `config:cache` na subida (`OPTIMIZE_ON_START=true`). **`queue`** e **`scheduler`** montam o mesmo volume e **não** reexecutam cache (`OPTIMIZE_ON_START=false`).

| Risco | Mitigação |
|-------|-----------|
| Alteração de `.env` no Coolify sem recache | Reiniciar `php` ou `artisan config:clear` + `config:cache` no container php, depois reiniciar workers |
| Ordem de subida | `queue`/`scheduler` dependem de `php` healthy |
| Credenciais em imagem | Nenhum secret no Dockerfile; apenas variáveis em runtime |

## Uploads e Nginx

O serviço `web` monta `nexshape-storage` (read-only) e serve `/storage/` via alias para `storage/app/public`. O `php` mantém o volume read-write e corre `storage:link` no entrypoint.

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

## Rollback (release anterior)

1. No Coolify, reverter o deploy para o commit/imagem anterior (ou fixar tag de imagem).
2. **Não** executar `migrate:rollback` em produção sem análise; se a release nova aplicou migrations, restaure backup de BD **anterior** à migration ou mantenha schema compatível com código antigo.
3. Limpar `bootstrap/cache` se variáveis de ambiente mudaram entre releases: `docker compose exec php php artisan config:clear`.
4. Validar `GET /up` e filas (`queue:work` nos logs).

---

## Logs e saúde

- Logs: driver `json-file` com rotação nos serviços.
- Healthchecks: MySQL, Redis, PHP-FPM, Nginx (`/up`).
- `restart: unless-stopped` em todos os serviços.

---

## Build da imagem (`docker/production/Dockerfile`)

Multi-stage: **frontend** (Node 20 Bookworm) → **vendor** (PHP CLI Bookworm + binário Composer) → **php-runtime** / **nginx-runtime**.

| Estágio | Base | Notas |
|---------|------|--------|
| `frontend` | `node:20-bookworm-slim` | `npm ci` + `vite build` |
| `vendor` | `php:8.3-cli-bookworm` | `COPY --from=composer:2` — **não** usar `FROM composer:2` com `apt-get` (imagem Composer é **Alpine** → `apt-get` inexistente → **exit 127**) |
| `php-runtime` | `php:8.3-fpm-bookworm` | Mesmas extensões que o estágio vendor (`install-php-extensions.sh`) |
| `nginx-runtime` | `nginx:1.27-alpine` | Apenas `public/` + config Nginx |

Extensões PHP (vendor + FPM): `bcmath`, `curl`, `exif`, `fileinfo`, `gd`, `intl`, `mbstring`, `opcache`, `pcntl`, `pdo_mysql`, `xml`, `zip`, **redis** (PECL) — alinhadas ao `composer.lock` / Laravel 11.

Antes do `composer install` final (com scripts), o estágio `vendor` cria `storage/framework/{views,cache,sessions}`, `storage/logs` e `bootstrap/cache`. Sem isso, `package:discover` falha no CI/Coolify com *Please provide a valid cache path.* O `.dockerignore` na raiz evita que artefactos locais (`vendor`, `.env`, caches de `storage`) mascarem o problema no build da workstation.

No Compose, só **`php`** e **`web`** declaram `build`; workers reutilizam a tag `NEXSHAPE_PHP_IMAGE` para evitar builds paralelos duplicados no Coolify.

---

## Validação local (homologação da stack)

Na raiz do monorepo, com Docker Desktop:

```powershell
copy docker\env.production.example docker\.env.production
# Preencher senhas e APP_KEY (não commitar)
docker compose -f docker/compose.production.yaml --env-file docker/.env.production config
docker compose -f docker/compose.production.yaml --env-file docker/.env.production build --progress=plain php web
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
| Reverb / tempo real | Serviço `reverb` no Compose; proxy WSS no Coolify ainda pendente em ops |
| Backup S3 | Preparado em `.env`; integração não configurada |

*Nenhum deploy foi executado nesta entrega.*