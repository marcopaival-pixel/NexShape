# Sequência de homologação — pós-release seeders/catálogo (VPS)

**Build imutável atual (main pós-#28):** `fc9d8122c164809c917643e04b6d0360e6171427` → `nexshape-production-php:alpine-fc9d812`, `nexshape-production-web:fc9d812` (allowlist `validate-compose-config.py`; regressão `docker/staging/test-staging-allowlist-fc9d812.sh`).

**Produção: NO-GO.** Rebuild apenas na VPS; não alterar `projetoacademia`, volumes prod ou Coolify Strict.

## 1. Build e validação da imagem PHP Alpine

```bash
cd /caminho/NexShape
git fetch && git checkout main && git pull
# Fixar no commit empacotado (ex. merge PR #20): 79e19149330f0144d33f97877ed675c0d684f1e3 → tag alpine-79e1914
CODE_SHA=79e19149330f0144d33f97877ed675c0d684f1e3
SHORT7=79e1914
git checkout "$CODE_SHA"
docker build --platform linux/amd64 -f docker/production/Dockerfile.php-alpine --target php-runtime \
  --build-arg NEXSHAPE_BUILD_VERSION=alpine-${SHORT7} \
  -t nexshape-production-php:alpine-${SHORT7} .
bash docker/production/validate-alpine-poc.sh   # inclui validate-production-php-image.sh (arranque real FPM — exit 78)
# Ver docs/security/PHP_FPM_EXIT_78.md
# Grype / Trivy conforme docs/security/PHP_ALPINE_VALIDATION.md
```

## 2. Tag staging e guards

Atualizar `docker/.env.staging`:

```bash
NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-79e1914
NEXSHAPE_PULL_POLICY=never
```

```bash
bash docker/staging/staging-ops.sh validate-config
bash docker/staging/staging-ops.sh validate
```

Rollback: `alpine-90b43eb`, `alpine-e0cadb9`, `alpine-poc` (allowlist).

## 3. Nginx / assets

Imagem web atual (VPS): `nexshape-production-web:4b72297` (mesmo `CODE_SHA` que PHP `alpine-4b72297`). Rollback allowlist: `7218ea4` (imagem antiga indisponível na VPS). Se `php artisan about` / Vite `REVERB_APP_KEY` mudaram no commit, verificar bundle:

```bash
docker run --rm nexshape-production-web:4b72297 \
  sh -c 'grep -rho "staging-reverb-key-change-me" public/build/assets/*.js 2>/dev/null | head -1'
```

Se assets PHP/backend mudaram rotas ou chaves Reverb compiladas, **rebuild web** com o mesmo `CODE_SHA` e atualizar `NEXSHAPE_WEB_IMAGE` + allowlist em `validate-compose-config.py`.

## 4. Backup antes das migrations

```bash
# Backup exclusivo nexshape_staging (nunca projetoacademia)
bash docker/staging/staging-ops.sh  # usar procedimento backup documentado em C13
```

## 5. Migrations (264) e catálogo

```bash
docker compose -p nexshape-staging-1 -f docker/compose.staging.yaml --env-file docker/.env.staging \
  run --rm --no-deps php php artisan migrate --force --no-interaction

# Validar
docker compose ... run --rm --no-deps php php artisan migrate:status
# MySQL: COUNT migrations = 264; information_schema tables = 221

docker compose ... run --rm --no-deps php php artisan app:catalog:seed --dry-run --force
docker compose ... run --rm --no-deps php php artisan app:catalog:seed --force
```

## 6. Finance Hub — reclassificação

```bash
docker compose ... run --rm --no-deps php php artisan finance:reclassify-payments
docker compose ... run --rm --no-deps php php artisan finance:reclassify-payments --apply --webhooks
```

Revisar saída dry-run antes de `--apply`.

## 7. Secrets e bootstrap

Em `docker/.env.staging` (mode 600): `MASTER_USER_PASSWORD`, `QA_SEED_USER_PASSWORD` — valores fortes, nunca em Git.

```bash
bash docker/staging/staging-ops.sh init
```

`init` pula seed se `users` > 0. QA opcional:

```bash
docker compose ... run --rm --no-deps php php artisan db:seed --class=TenantSecurityTestSeeder --force
```

## 8. Healthcheck e browser

```bash
curl -sS http://127.0.0.1:18081/up
# Túnel SSH 18081 / 18082 conforme STAGING_HOMOLOGATION_PLAN.md
```