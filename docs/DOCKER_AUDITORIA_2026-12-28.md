# Auditoria Docker — NexShape (2026-12-28)

## 1. Estrutura do repositório

| Caminho | Papel |
|---------|--------|
| `backend/` | Laravel **11.31**, PHP **^8.2**, API + painel |
| `android/` | Cliente mobile Kotlin |
| `docker/` | Compose Sail + stack produção |
| `ai-orchestrator/` | Placeholder (IA no `backend/`) |

Raiz `package.json` apenas encaminha `npm run build` → `backend/`.

## 2. Dependências runtime

### PHP (`backend/composer.json`)

- **PHP:** ^8.2 (CI: 8.2; Sail local: runtime **8.5**)
- **Extensões implícitas:** `pdo_mysql`, `mbstring`, `openssl`, `curl`, `fileinfo`, `zip`, `xml`, `json`, `gd`, `intl`, `bcmath`, `pcntl`, `redis` (phpredis)
- Pacotes relevantes: `dompdf`, `endroid/qr-code`, `google/apiclient`, `openai-php/client`, `league/flysystem-aws-s3-v3`, `sentry/sentry-laravel`, `spatie/laravel-backup`, `laravel/reverb` (opcional), `laravel/pulse`

### Node (`backend/package.json`)

- Vite **^6**, Tailwind 3; build: `vite build` → `public/build/`

## 3. Docker existente antes desta entrega

| Artefacto | Estado |
|-----------|--------|
| `docker/compose.yaml` | Sail — **preservado** |
| Dockerfiles produção | **Inexistentes** — criados em `docker/production/` |
| `backend/.env.example.production` | Template legado VM/Apache — mantido; complementado por `docker/env.production.example` |

### Observação Sail

`docker/compose.yaml` referencia paths relativos a `backend/` (vendor Sail, volume `.`). Executar a partir de `backend/` com `-f ../docker/compose.yaml` (ver [docker/README.md](../docker/README.md)).

## 4. Meilisearch

- Presente apenas no Compose Sail.
- **Nenhuma** referência Scout/Meilisearch no código.
- **Removido** da stack produção.

## 5. Filas e scheduler

- Padrão dev: `QUEUE_CONNECTION=database`; produção recomendada: **redis**.
- Jobs `ShouldQueue`: PDF, Omni, evolution report, faturas, Bug Surgeon, etc.
- `routes/console.php`: backup Spatie, créditos IA, purge logs, comissões, `pulse:work`.
- Supervisor exemplo: filas `default,pdf,webhooks,ai` — replicado no serviço `queue`.

## 6. Integrações preservadas (via `.env`)

Mercado Pago, OpenAI, SMTP, Google OAuth/Vision, Portal Central SSO, Finance Hub, Sanctum/mobile, Asaas, omnichannel — todas mapeadas em `docker/env.production.example` / `backend/.env.example`.

## 7. Correção build Docker — Composer exit 1 (2026-12-29, `package:discover`)

| Item | Detalhe |
|------|---------|
| Sintoma | `target web` / estágio `vendor`: `composer install --optimize-autoloader` → **exit 1** após commit `a2ff9d2` |
| Log (CI `52417523782`, Coolify) | `Script @php artisan package:discover` → `Please provide a valid cache path.` (`Illuminate\View\Compilers\Compiler.php:67`) |
| Causa raiz | `post-autoload-dump` executa `package:discover`, que boota o Laravel/Blade. Em clone CI/Coolify **não existem** `storage/framework/views` (e afins) — ignorados no Git. Build local “passava” porque o contexto Docker incluía pastas `storage/` da máquina de desenvolvimento. |
| Correção | `RUN mkdir -p` dos diretórios Laravel **antes** do segundo `composer install` no estágio `vendor`; `.dockerignore` na raiz para alinhar contexto ao Git/CI (sem `.env`, `vendor`, `node_modules`, caches de `storage`) |
| Evidência | `docker build --no-cache` `php-runtime` + `nginx-runtime` OK; `docker compose build web php` OK; workflow Docker Production deve passar após push |

## 8. Correção build Docker (2026-12-28, exit 127 no target `web`)

| Item | Detalhe |
|------|---------|
| Causa raiz | Estágio `vendor` usava `FROM composer:2` (Alpine) com `apt-get` / `docker-php-ext-install` (Debian) → **comando inexistente → exit 127** |
| Correção | `FROM php:8.3-cli-bookworm` + `COPY --from=composer:2 /usr/bin/composer`; extensões partilhadas via `install-php-extensions.sh` |
| PHP runtime | `ARG PHP_VERSION=8.3` alinhado à VPS; FPM e vendor na mesma família Bookworm |
| Compose | `build` apenas em `php` e `web`; workers usam `NEXSHAPE_PHP_IMAGE` (evita builds paralelos duplicados) |

## 9. Correção Coolify (2026-12-28, revisão variáveis)

| Alteração | Detalhe |
|-----------|---------|
| `x-laravel-environment` | Anchor YAML partilhado por `php`, `queue`, `scheduler` com `${VAR}` para deteção no Coolify |
| `APP_KEY` / credenciais | Obrigatórias via `:?`; `APP_ENV=production`, `APP_DEBUG=false` por default |
| Nginx `/storage` | Volume `nexshape-storage` no `web` + `alias` para uploads |
| Entrypoint | Valida `APP_KEY`; `gosu` + `chown` em volumes; cache só no `php-fpm` |
| Duplicado | Removido `docker/.env.production.example`; canónico `docker/env.production.example` |
| Docs | `docs/COOLIFY_VARIAVEIS_CHECKLIST.md`, rollback e base directory `docker` |

## 10. Estado da validação

| Verificação | Resultado |
|-------------|-----------|
| Análise estática compose/Dockerfile | Feito (revisão manual) |
| `docker compose config` | **OK** (2026-12-28, após correção YAML `APP_KEY` quotada) |
| Caminhos `context: ..` / `dockerfile` | **OK** com base Coolify `docker` |
| `docker build` (`php-runtime` + `nginx-runtime`, `--no-cache`, PHP 8.3) | **OK** (2026-12-29, após `mkdir` storage + `.dockerignore`) |
| `docker compose build` (`web` + `php`, `--no-cache`) | **OK** (2026-12-29, env obrigatórias dummy no shell) |
| Comunicação entre containers / persistência / permissões em runtime | **Não testado** — sem stack levantada |
| Inicialização Laravel / filas / scheduler | **Não testado** — sem stack levantada |
| `composer validate` | **OK** |
| `npm ci` + `npm run build` | **OK** (Vite 6, `public/build/`) |
| `php artisan test` | **OK** — 114 testes passaram (2026-12-29) |
| `php artisan schedule:work` | **OK** — comando registado (Laravel 11) |
| Deploy Coolify | **Não executado** (por requisito) |

### Comandos recomendados antes do go-live

```powershell
cd C:\Projetos\NexShape\backend
composer test
npm ci
npm run build
composer audit --no-dev
```

```bash
docker compose -f docker/compose.production.yaml config
docker compose -f docker/compose.production.yaml build
```

## 9. Riscos residuais

1. **Volume `storage`:** substitui o diretório `storage/` da imagem — diretórios `framework/` devem existir na primeira subida (entrypoint não recria todos); se falhar, criar subpastas no volume ou ajustar entrypoint na homologação.
2. **Config cache partilhada** via volume `bootstrap/cache` entre php/queue/scheduler — após mudança de `.env`, reiniciar serviços PHP ou limpar cache.
3. **MYSQL healthcheck** com password em linha de comando — aceitável em rede interna Docker.
4. **Sail 8.5 vs produção 8.2** — intencional alinhamento com CI; smoke em homologação.

---

*Entrega preparatória — sem alteração de produção, DNS ou secrets no Git.*