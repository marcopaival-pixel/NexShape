# Remediação PHP / Web (Nginx) — política Strict (Coolify)

**Data:** 2026-12-29 (atualizado fase 2 — ver [PRODUCTION_HARDENING_PHASE2.md](./PRODUCTION_HARDENING_PHASE2.md))  
**Commit base analisado:** `c197221` / fase 1; fase 2: trixie, remoção cURL Nginx, Laravel 12.

## Situação inicial (scanner Grype na VPS)

| Imagem | Base | Problema |
|--------|------|----------|
| `nexshape-production-web` | `nginx:1.27-alpine` | **Alpine 3.21.3** (EOL no Grype); centenas de CVEs em OpenSSL, zlib, brotli, libxslt |
| `nexshape-production-php` | `php:8.3-fpm-bookworm` sem pin | Debian bookworm sem `apt upgrade`; pacotes `-dev` permaneciam no runtime após build de extensões |
| Composer (runtime) | Laravel **11.51.0** | Critical auth bypass, Symfony 7.4.8, Guzzle 7.10, jmespath 2.8.0, dompdf 3.1.5 |

CVEs priorizados pelo operador (Web): **CVE-2026-111497**, **CVE-2026-125350**, **CVE-2025-15467** — mitigados ao sair de Alpine 3.21 e aplicar `apk upgrade` em **3.24.4** (revalidar IDs no export pós-build).

## Correções implementadas (repositório)

### Web (`docker/production/Dockerfile` → `nginx-runtime`)

1. Base **`nginx:stable-alpine`** fixada por digest `sha256:83cc137…` (nginx **1.30.9**, Alpine **3.24.4**).
2. `apk upgrade --no-cache` (repositórios stable 3.24; **sem** edge).
3. Labels `nexshape.hardening` para rastreio no scanner.

### PHP (`php-runtime`)

1. Base `php:8.3-fpm-bookworm@sha256:9fb1ae5…` (PHP **8.3.38**).
2. `apt-get upgrade` antes das extensões.
3. `install-php-extensions.sh` com `NEXSHAPE_PURGE_PHP_BUILD_DEPS=1` no runtime — remove `-dev` e toolchain após `pecl redis`.
4. Mantidos: OPcache, FPM, workers, scheduler, entrypoint, healthchecks.

### Compose / CI

- `docker/compose.production.yaml`: `PHP_CLI_BASE_DIGEST`, `PHP_FPM_BASE_DIGEST`, `NGINX_BASE_DIGEST`; `platform: linux/amd64`.
- `.github/workflows/docker-production.yml`: mesmos digests nos `build-args` + validação de arquitetura (ver [DOCKER_AMD64_REMEDIATION.md](./DOCKER_AMD64_REMEDIATION.md)).

### Laravel (Composer — produção)

Atualização dirigida (`composer update` com pacotes de segurança; lock versionado):

| Pacote | Antes | Depois |
|--------|-------|--------|
| `laravel/framework` | 11.51.0 | **11.57.2** |
| `symfony/*` (http, mime, kernel) | 7.4.8 | **7.4.27** |
| `guzzlehttp/guzzle` | 7.10.0 | **7.19.2** |
| `mtdowling/jmespath.php` | 2.8.0 | **2.11.0** |
| `dompdf/dompdf` | 3.1.5 | **3.1.6** |
| `aws/aws-sdk-php` | 3.381.5 | **3.416.0** |
| `phpseclib/phpseclib` | 3.0.51 | **3.0.60** |
| `egulias/email-validator` | 4.0.4 | **4.0.7** |
| `league/commonmark` | 2.8.2 | **2.12.0** |

`composer audit` local (pós-update): **~44** advisories / **6** pacotes (era 190 / 30). Ver [PRE_LIBERACAO_DEPENDENCIAS.md](./PRE_LIBERACAO_DEPENDENCIAS.md).

## Riscos residuais (aceite documentado)

| Item | Motivo |
|------|--------|
| `laravel/reverb` &lt; 1.14 | Reverb **1.14+** exige **Laravel 12**; NexShape permanece em **11.57.x**. Advisory de *scaling mode* só se `REVERB_SCALING`/`redis` cluster multi-nó for usado. |
| Alguns GHSA em `laravel/framework` 11.x | Backports apenas em **12.74+** para DoS JSON/numeric — monitorar releases 11.x ou plano de upgrade major. |
| `symfony/yaml` | Presente em **dev** (PHPStan); não entra em `composer install --no-dev` da imagem. |

## Evidência local recomendada

```bash
# Build
docker build -f docker/production/Dockerfile --target php-runtime -t nexshape-php:audit-test .
docker build -f docker/production/Dockerfile --target nginx-runtime -t nexshape-web:audit-test .

# Scan (estação de desenvolvimento)
grype nexshape-web:audit-test --fail-on critical
grype nexshape-php:audit-test --fail-on critical

# Composer
cd backend && composer audit --format=table
```

**Produção:** revalidar no painel Coolify Strict após rebuild das **quatro** imagens (mysql, redis, php, web). **Não** executar `docker compose down -v`.

## Referências

- [DOCKER_SECURITY_AUDIT.md](./DOCKER_SECURITY_AUDIT.md)
- [COOLIFY_SCAN_TROUBLESHOOTING.md](./COOLIFY_SCAN_TROUBLESHOOTING.md)