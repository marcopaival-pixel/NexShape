# PHP-FPM exit 78 — causa raiz e correção

## Sintoma (staging VPS)

```
ERROR: failed to open error_log (/proc/self/fd/2): Permission denied (13)
ERROR: failed to post process the configuration
ERROR: FPM initialization failed
```

Container `php` com `ExitCode=78`, reinício contínuo; `web`, `queue`, `scheduler` e `reverb` não sobem (`depends_on: service_healthy`).

## Causa raiz

1. A imagem oficial `php:*-fpm` define em `docker.conf`:

   - `[global] error_log = /proc/self/fd/2`
   - `[www] access.log = /proc/self/fd/2`

2. O entrypoint NexShape executa como **root**, ajusta volumes (`chown www-data`) e reexecuta com **`gosu www-data`** antes de `exec php-fpm -F`.

3. `php-fpm -t` (teste estático) **não reproduz** o mesmo caminho de código que abre o ficheiro de log no arranque do master.

4. Com `gosu`, o processo efetivo é **www-data** (UID 82 Alpine). O PHP-FPM tenta `open("/proc/self/fd/2", …)` para `error_log`/`access.log`. O kernel expõe metadados do descritor herdado (pipe do logging Docker) de forma que **`open()` falha com EACCES**, embora `write(2)` no fd 2 ainda funcione para o shell.

5. Isto manifesta-se sobretudo em **`docker run -d` sem TTY** (produção/staging real), não em `docker run -it` ou apenas `php-fpm -t`.

`error_log = /dev/stderr` **não resolve**: resolve para o mesmo descritor e o mesmo `open()` falha.

## Correção

- `docker/production/php/php-fpm.d/zzz-nexshape-fpm-logging.conf` — carregado **depois** de `docker.conf`, redefine:

  - `error_log` → `storage/logs/php-fpm-error.log`
  - `access.log` → `storage/logs/php-fpm-access.log`

- `docker-entrypoint.sh` — `ensure_php_fpm_log_files` cria os ficheiros com `umask 007` e mode `660` antes de `bootstrap_app`.

- Logs ficam no volume `storage` (já com `json-file` no compose para stdout/stderr de Artisan). Rotação operacional: limite de disco via volume + política de retenção Laravel/`max-file` do driver; ficheiros FPM são pequenos (master + access).

## Regressão automática

| Script | O que valida |
|--------|----------------|
| `nexshape-validate-php-fpm-runtime.sh` | Build + `docker run`: entrypoint real, FPM em background, TCP :9000, FastCGI `/ping`, user `www-data`, logs graváveis |
| `validate-production-php-image.sh` | Acima + contentor **detached sem TTY** 12s estável |

Reprodução local do bug (imagem **sem** `zzz-nexshape-fpm-logging.conf`):

```bash
docker run -d --platform linux/amd64 --init \
  -e APP_KEY=base64:dGVzdGtleXRlc3RrZXl0ZXN0a2V5dGVzdGU= \
  -e DB_CONNECTION=sqlite -e RUN_MIGRATIONS=false -e OPTIMIZE_ON_START=false \
  nexshape-production-php:alpine-poc php-fpm -F
# ExitCode=78, Permission denied em /proc/self/fd/2
```

## VPS — build e validação

```bash
cd /path/to/NexShape
CODE_SHA="$(git rev-parse --short HEAD)"
docker build --platform linux/amd64 -f docker/production/Dockerfile.php-alpine \
  --target php-runtime \
  --build-arg NEXSHAPE_BUILD_VERSION="alpine-${CODE_SHA}" \
  -t "nexshape-production-php:alpine-${CODE_SHA}" .
bash docker/production/validate-production-php-image.sh "nexshape-production-php:alpine-${CODE_SHA}"
```

Atualizar `NEXSHAPE_PHP_IMAGE` e allowlist em `docker/staging/validate-compose-config.py`, depois `staging-ops.sh` (checks `/up`, OPcache FPM, `php-fpm -t`).

## Rollback (preserva volumes e MySQL)

1. Reverter `NEXSHAPE_PHP_IMAGE` na allowlist anterior (ex. `alpine-d88f7bb`) em `docker/.env.staging`.
2. `docker compose -f docker/compose.staging.yaml --env-file docker/.env.staging up -d php`
3. **Não** remover volumes `nexshape-staging-storage` / `nexshape-staging-bootstrap-cache`.
4. Se a nova tag falhar, o rollback restaura o comportamento anterior (com exit 78 na tag antiga até aplicar esta correção).