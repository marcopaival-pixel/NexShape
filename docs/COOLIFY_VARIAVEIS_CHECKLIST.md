# Checklist — variáveis no Coolify (NexShape produção)

Cadastre no recurso **Docker Compose** (ambiente do projeto). O ficheiro `docker/compose.production.yaml` referencia estas chaves via `${VAR}` para o Coolify listá-las automaticamente.

**Serviços consumidores:** `php`, `queue`, `scheduler` e `reverb` partilham o anchor `x-laravel-environment`. `mysql` e `redis` usam apenas credenciais de infra. `web` (Nginx) não recebe variáveis Laravel.

**Release:** `NEXSHAPE_IMAGE_TAG` (ex. git SHA), opcional `NEXSHAPE_PHP_IMAGE` / `NEXSHAPE_WEB_IMAGE` / `NEXSHAPE_MYSQL_IMAGE` / `NEXSHAPE_REDIS_IMAGE` (GHCR ou build Coolify) — [PRODUCAO_REQUISITOS_INFRA.md](./PRODUCAO_REQUISITOS_INFRA.md). Opcional `MYSQL_BASE_DIGEST`, `REDIS_BASE_DIGEST`, `PHP_CLI_BASE_DIGEST`, `PHP_FPM_BASE_DIGEST` e `NGINX_BASE_DIGEST` ao rebuildar imagens endurecidas (VPS **linux/amd64**; remova `PHP_BASE_DIGEST` legado se ainda existir no painel) — [security/DOCKER_SECURITY_AUDIT.md](./security/DOCKER_SECURITY_AUDIT.md), [security/PHP_WEB_REMEDIATION.md](./security/PHP_WEB_REMEDIATION.md), [security/REDIS_REMEDIATION.md](./security/REDIS_REMEDIATION.md).

---

## Obrigatórias (deploy falha ou app insegura sem elas)

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `APP_KEY` | Criptografia Laravel (sessões, cookies). **Migrar:** copiar do `.env` legado; nunca `key:generate` com BD existente | php, queue, scheduler |
| `DB_PASSWORD` | Utilizador MySQL da aplicação | mysql (+ Laravel) |
| `MYSQL_ROOT_PASSWORD` | Root MySQL (backup, healthcheck) | mysql |
| `REDIS_PASSWORD` | Auth Redis (sessão, cache, filas) | redis (+ Laravel) |

## Fortemente recomendadas (produção)

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `APP_URL` | URL canónica HTTPS | php, queue, scheduler |
| `APP_PUBLIC_URL` | Mercado Pago, links públicos | php, queue, scheduler |
| `SESSION_DOMAIN` | Cookie de sessão (ex.: `nexshape.paivatech.com.br`) | php, queue, scheduler |
| `MP_ACCESS_TOKEN` | Pagamentos Mercado Pago | php, queue, scheduler |
| `MP_WEBHOOK_SECRET` | HMAC webhooks MP | php, queue, scheduler |
| `OMNI_WEBHOOK_SECRET` | Webhook omnichannel (503 se vazio em production) | php, queue, scheduler |
| `OPENAI_API_KEY` | Chat / IA / importação treino | php, queue, scheduler |
| `MAIL_HOST`, `MAIL_PORT`, `MAIL_USERNAME`, `MAIL_PASSWORD` | SMTP transacional | php, queue, scheduler |
| `MAIL_FROM_ADDRESS` | Remetente | php, queue, scheduler |

## Integrações (conforme uso)

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `PORTAL_CENTRAL_SSO_ENABLED` | SSO HUB PaivaTech | php, queue, scheduler |
| `PORTAL_CENTRAL_SSO_SECRET_KEY` | Secret JWT SSO | php, queue, scheduler |
| `PORTAL_CENTRAL_SYSTEM_ID` | UUID sistema no HUB | php, queue, scheduler |
| `FINANCE_HUB_READ_TOKEN` | API read-only Finance Hub | php, queue, scheduler |
| `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_REDIRECT_URL` | Login Google | php, queue, scheduler |
| `GOOGLE_VISION_API_KEY` | OCR foto treino | php, queue, scheduler |
| `SANCTUM_STATEFUL_DOMAINS` | API mobile / Sanctum | php, queue, scheduler |
| `BUG_SURGEON_AGENT_TOKEN` | Agente de diagnóstico | php, queue, scheduler |

## Loja, PDF, armazenamento

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `SHOP_PUBLIC_COMPANY_ID` | Vitrine `/loja` | php, queue, scheduler |
| `SHOP_CHECKOUT_REQUIRE_CPF`, `SHOP_CHECKOUT_REQUIRE_PHONE` | Checkout | php, queue, scheduler |
| `PDF_HISTORICO_DISK`, `PDF_HISTORICO_DIRECTORY` | PDFs histórico | php, queue, scheduler |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_BUCKET` | S3 uploads/backups | php, queue, scheduler |
| `BACKUP_DISK`, `BACKUP_ARCHIVE_PASSWORD`, `BACKUP_NOTIFICATION_EMAIL` | Spatie Backup | php, queue, scheduler |
| `AWS_BACKUP_*` | Backup em S3 | php, queue, scheduler |

## Broadcasting (se tempo real ativo)

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `BROADCAST_CONNECTION` | `log` (padrão) ou `reverb` | php, queue, scheduler, reverb |
| `REVERB_APP_ID`, `REVERB_APP_KEY`, `REVERB_APP_SECRET` | Credenciais Reverb | idem |
| `REVERB_HOST`, `REVERB_PORT`, `REVERB_SCHEME` | Clientes (HTTPS/WSS) | idem |
| `REVERB_SERVER_PORT` | Porta interna (8080) | reverb |

## Operacional / bootstrap (php)

| Variável | Finalidade | Consumidores |
|----------|------------|--------------|
| `RUN_MIGRATIONS` | `true` apenas uma vez para `migrate --force` controlado | **só php** (padrão `false`) |
| `OPTIMIZE_ON_START` | `config:cache` na subida do php (padrão `true`) | **só php**; queue/scheduler forçam `false` |

## Opcionais com default no Compose

Têm default em `compose.production.yaml`: `APP_NAME`, `APP_ENV` (`production`), `APP_DEBUG` (`false`), `DB_*` (host interno `mysql`), `REDIS_*` (host `redis`), `SESSION_DRIVER`, `CACHE_STORE`, `QUEUE_CONNECTION` (`redis`), `LOG_*`, `OPENFOODFACTS_*`, `WHATSAPP_*`, `SENTRY_*`, etc. Ajuste se necessário; ver `docker/env.production.example`.

---

## Após alterar variáveis no Coolify

1. Reinicie o serviço **`php`** para regenerar `bootstrap/cache` (`OPTIMIZE_ON_START=true`), **ou** execute `php artisan config:clear` + `config:cache` no container php.
2. Reinicie **`queue`** e **`scheduler`** (usam cache partilhado em `nexshape-bootstrap-cache`).

Ver também [DOCKER_PRODUCAO_COOLIFY.md](./DOCKER_PRODUCAO_COOLIFY.md) (backup, migração, rollback).