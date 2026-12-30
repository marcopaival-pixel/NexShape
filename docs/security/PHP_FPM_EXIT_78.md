# PHP-FPM exit 78 — causa raiz, correção e operação

## Sintoma (staging VPS)

```
ERROR: failed to open error_log (/proc/self/fd/2): Permission denied (13)
ERROR: failed to post process the configuration
ERROR: FPM initialization failed
```

Container `php` com `ExitCode=78`; serviços dependentes não sobem (`depends_on: service_healthy`).

## Causa raiz

1. Imagem oficial `php:*-fpm`: `docker.conf` define `error_log` / `access.log` → `/proc/self/fd/2`.
2. Entrypoint NexShape: `root` → `gosu www-data` → `exec php-fpm -F`.
3. Como **www-data**, o FPM faz `open("/proc/self/fd/2")` e falha (EACCES) em `docker run -d` sem TTY.
4. `php-fpm -t` **não** reproduz esse `open()` no arranque do master.

## Correção de logs

- `zzz-nexshape-fpm-logging.conf` → `storage/logs/php-fpm-{error,access}.log`
- `ensure_php_fpm_log_files` no entrypoint (ficheiros regulares `660`, owner `www-data`, escrita validada).

## Rotação e retenção (FPM)

Os logs FPM **não** entram no `max-file` do driver Docker nem na rotação Laravel.

| Mecanismo | Descrição |
|-----------|-----------|
| `nexshape-rotate-php-fpm-logs.sh` | Rotação por **tamanho** (`PHP_FPM_LOG_MAX_BYTES`, default 10 MiB), **retenção** (`PHP_FPM_LOG_RETAIN`, default 5), **gzip** (`PHP_FPM_LOG_COMPRESS=1`) |
| Loop no entrypoint | Apenas no serviço `php-fpm`: `PHP_FPM_LOGROTATE_INTERVAL_SEC` (default 3600 s) |
| Reabertura FPM | `SIGUSR1` ao master após rotação |

Variáveis opcionais (Coolify / compose):

- `PHP_FPM_LOG_MAX_BYTES`
- `PHP_FPM_LOG_RETAIN`
- `PHP_FPM_LOG_COMPRESS`
- `PHP_FPM_LOGROTATE_INTERVAL_SEC`

Teste: `bash docker/production/test-php-fpm-log-rotation.sh <image>`.

## Regressão automática

| Script | Validação |
|--------|-----------|
| `nexshape-validate-php-fpm-runtime.sh` | Entrypoint real, root→gosu→www-data, `:9000`, FastCGI `/ping`, OPcache via FPM, logs `660` graváveis por www-data |
| `validate-production-php-image.sh` | Acima + container **detached** sem TTY |
| `nexshape-fcgi-ping.sh` | FastCGI real (`cgi-fcgi` em runtime; fallback PHP) |

`NEXSHAPE_TEST_APP_KEY` sintética (32 bytes, AES-256-CBC): ver `docker/production/nexshape-test-app-key.env`.

## CI — falha Docker Production Build #49 / #50 (commit a8f4a19)

| Job | Etapa | Resultado |
|-----|-------|-----------|
| `build` | Build PHP runtime (Debian/trixie) | **OK** |
| `build` | Validate PHP image (`nexshape-validate-php-fpm-runtime.sh`) | **FALHA** — FastCGI: `libfcgi-bin` removido após build; cliente PHP incompleto; `APP_KEY` de teste com 26 bytes |

Não foi falha de publicação GHCR: o push foi **skipped** porque a validação falhou antes.

## VPS — build Alpine (staging)

```bash
cd /path/to/NexShape
CODE_SHA="$(git rev-parse --short HEAD)"
docker build --platform linux/amd64 -f docker/production/Dockerfile.php-alpine \
  --target php-runtime \
  --build-arg NEXSHAPE_BUILD_VERSION="alpine-${CODE_SHA}" \
  -t "nexshape-production-php:alpine-${CODE_SHA}" .
bash docker/production/validate-production-php-image.sh "nexshape-production-php:alpine-${CODE_SHA}"
bash docker/production/test-php-fpm-log-rotation.sh "nexshape-production-php:alpine-${CODE_SHA}"
```

Atualizar `NEXSHAPE_PHP_IMAGE` em `docker/.env.staging` e allowlist em `docker/staging/validate-compose-config.py`.

```bash
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  --env-file docker/.env.staging \
  up -d php
bash docker/staging/staging-ops.sh validate
```

## Rollback (volumes e MySQL preservados)

**Atenção:** `nexshape-production-php:alpine-d88f7bb` e `alpine-64390bf` **ainda reproduzem exit 78** — não restauram PHP-FPM operacional. Rollback só serve para reversão de código/config **após** uma tag corrigida estar em produção na VPS.

```bash
# 1. Reverter NEXSHAPE_PHP_IMAGE em docker/.env.staging para tag anterior permitida
# 2. Subir apenas php (projeto e overrides obrigatórios):
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  --env-file docker/.env.staging \
  up -d php
```

Não remover volumes `nexshape-staging-1-storage` / `nexshape-staging-1-bootstrap-cache`.