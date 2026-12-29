# POC PHP-FPM Alpine — produção NexShape

**Branch:** `security/poc-php-alpine-production`  
**Commit de referência (base):** `85af0a0be11ee89bf74cef97734e75d2151b782a`  
**Dockerfile experimental:** `docker/production/Dockerfile.php-alpine`  
**Tag de imagem:** `nexshape-production-php:alpine-poc`  
**Data:** 2026-12-29

---

## Objetivo

Avaliar se **PHP 8.3 FPM em Alpine 3.25** (musl, `linux/amd64`) reduz vulnerabilidades **High/Critical** reportadas por Grype/Trivy na imagem Debian trixie atual, **sem** remover funcionalidades Laravel, integrações, backup nem workers.

**Não altera:** `docker/production/Dockerfile`, Compose de produção, Nginx, Redis, MySQL server, credenciais, volumes, deploy nem scanner (salvo scripts auxiliares desta POC).

---

## Base homologada (amd64)

| Variante | Ref | Digest `linux/amd64` | Versão upstream |
|----------|-----|----------------------|-----------------|
| CLI (vendor) | `php:8.3-cli-alpine` | `sha256:802098aa6d87e9ae8f57b66e3ef87df2d14b688c677ec8a299ce1997d41b2eae` | PHP **8.3.38**, Alpine **3.25** |
| FPM (runtime) | `php:8.3-fpm-alpine` | `sha256:1061d28805c2fb1c748a8dba4a7395c61efc1d3d9a59c95511ddecf2f4799350` | PHP **8.3.38**, Alpine **3.25** |

Atualizar digests:

```bash
bash docker/production/resolve-php-alpine-digests.sh
```

(espelha `resolve-php-base-digests.sh` para Debian.)

---

## Artefatos

| Arquivo | Função |
|---------|--------|
| `docker/production/Dockerfile.php-alpine` | Multi-stage: gosu, frontend Vite, vendor Composer, `php-runtime` FPM |
| `docker/production/install-php-extensions-alpine.sh` | Extensões + purge de toolchain (`apk`) |
| `docker/production/validate-build-arch-alpine.sh` | Fail-fast amd64, musl, extensões, `php-fpm -t`, Laravel 12.78.0 |
| `docker/production/compare-php-extensions.sh` | Diff Debian vs Alpine (`php -m`) |
| `docker/production/validate-alpine-poc.sh` | Build + validações + Syft/Grype/Trivy (VPS) |

**Preservado do Debian:** `docker-entrypoint.sh`, `php/conf.d/`, `php-fpm.d/zz-docker.conf`, fluxo workers/scheduler/Reverb, `gosu` estático (stage Go), vendor `--no-dev`, OPcache de produção.

**Cliente SQL no container PHP:** `mariadb-client` (ferramentas `mysql` / `mysqldump` compatíveis com servidor **MySQL 8.4**; não substitui o serviço MySQL do Compose).

**musl vs glibc:** extensões compiladas no estágio Alpine linkam `libc.musl`; validação em `validate-build-arch-alpine.sh` rejeita binário PHP glibc.

**cURL CLI (Alpine):** o pacote `curl` APK pode instalar `/usr/bin/curl`. O runtime remove o pacote só se `apk info -e curl`, depois `rm -f /usr/bin/curl`, mantendo **libcurl** + **ext-curl** — sem `|| true` na cadeia `RUN` (falhas de `apk upgrade`/purge não são mascaradas).

---

## Build e tag

Na **raiz do monorepo** (contexto igual ao Dockerfile de produção):

```bash
git checkout security/poc-php-alpine-production

docker build \
  --platform linux/amd64 \
  -f docker/production/Dockerfile.php-alpine \
  --target php-runtime \
  --build-arg NEXSHAPE_BUILD_VERSION=alpine-poc \
  -t nexshape-production-php:alpine-poc \
  .
```

---

## Validação automatizada (build-time)

```bash
docker run --rm --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh \
  nexshape-production-php:alpine-poc
```

Inclui: `uname -m`, `PHP_INT_SIZE`, módulos canônicos, `gosu`, ausência de `/usr/bin/curl`, `php-fpm -t`, presença de `mysql`/`mysqldump`, `laravel/framework` **v12.78.0**.

---

## Comparação de extensões

```bash
# Requer imagem Debian de referência local (ex.: tag 112eb82)
bash docker/production/compare-php-extensions.sh \
  nexshape-production-php:112eb82 \
  nexshape-production-php:alpine-poc
```

Lista canônica: ver `compare-php-extensions.sh` (inclui `pdo_sqlite`, `sodium`, `dom`, `xmlreader`, etc.).

---

## Auditoria de segurança (VPS — fonte da verdade)

```bash
NEXSHAPE_ALPINE_TAG=alpine-poc \
  bash docker/production/validate-alpine-poc.sh
```

Ou manualmente (mesmas versões de scanner da produção — ver `scan-production-images.sh`):

```bash
REPORT=/root/nexshape-security/alpine-poc

docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  anchore/syft@sha256:4cc92b64ca74ffca4c94d4c8fcc01f217731375300be14d0b6eeb2e82eaa110a \
  nexshape-production-php:alpine-poc -o json >"$REPORT/syft.json"

docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  anchore/grype@sha256:621d56d1d68106b787022c81546f7e0a36202a25d1239f0c20195fab8c16f7ea \
  nexshape-production-php:alpine-poc -o table | tee "$REPORT/grype.txt"

docker run --rm -v /var/run/docker.sock:/var/run/docker.sock \
  aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36 \
  image --severity HIGH,CRITICAL nexshape-production-php:alpine-poc | tee "$REPORT/trivy.txt"
```

**Comparar com Debian** `nexshape-production-php:112eb82` (mesmos comandos).

**Sem exclusões genéricas** no scanner.

---

## Testes — executados vs pendentes

| Teste | Onde | Status (2026-12-29) |
|-------|------|---------------------|
| Build `linux/amd64` | Dev (Windows/Docker) | **Executado** — imagem `alpine-poc` gerada |
| `nexshape-validate-build-arch.sh` | Build + `docker run` | **Executado** — OK no build |
| `php -m` / compare-extensions | VPS ou dev | **Pendente** na VPS se imagem Debian ref. ausente |
| Syft / Grype / Trivy | VPS (`validate-alpine-poc.sh`) | **Pendente** (authoritative Strict) |
| Grype dev (smoke) | Docker local | **Executado** — 0 Critical, 2 High (`sqlite-libs`) — Grype 0.121.0 |
| Grype/Trivy VPS | `validate-alpine-poc.sh` | **Executado** — 741320643 bytes; Trivy 0 H/C; ver SECURITY_FINAL_BLOCKERS.md |
| Trivy dev (smoke) | Docker local | **Executado** — 0 High/Critical — Trivy 0.77.0 (alpine + gosu + composer-vendor) |
| Grype/Trivy Debian `112eb82` | VPS | **Já documentado** na auditoria 2026-12-29 (baseline) |
| `composer audit` | `validate-alpine-poc.sh` (`docker cp` + `composer:2`) | **Executado** dev 2026-12-29 — 0 advisories |
| Laravel `phpunit` / Pest | Ambiente com `.env` test | **Pendente** |
| Auth, multiempresa, APIs, MP/Asaas, Finance Hub, SSO, IA, PDF, imagens, filas, HTTPS, Redis, backup/restore, i18n/fontes | **Staging 1** (`compose.staging.yaml`) | **Prioridade** — [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md) |
| `mysqldump` TLS/auth vs MySQL 8.4 | Container POC + MySQL de teste | **Pendente** |

---

## Tamanho (dev local)

| Imagem | Tamanho reportado (`docker images`) |
|--------|-------------------------------------|
| `nexshape-production-php:alpine-poc` | ~**758 MB** (build local amd64) |
| `nexshape-production-php:112eb82` (Debian) | Medir na VPS (`docker images`) — tipicamente maior (glibc + `default-mysql-client`/Perl stack) |

---

## Decisão técnica preliminar (pré-commit)

1. **Build Alpine é viável** com Laravel 12.78.0, mesmas extensões canônicas e entrypoint existente.
2. **Ganho de segurança** só é mensurável após Grype/Trivy na VPS; baseline Debian permanece **17 Critical / 133 High** (Grype) na auditoria recente.
3. **Risco musl:** bibliotecas PHP/PECL e pacotes Alpine podem divergir do caminho glibc testado em produção — exige bateria funcional completa antes de qualquer troca de `Dockerfile` principal.
4. **MySQL client:** `mariadb-client` no Alpine é decisão de **cliente**, não troca do servidor MySQL; validar `mysqldump --ssl*` e credenciais reais em staging.
5. **SQLite / CVE-2026-154739/740:** `NEXSHAPE_ALPINE_SQLITE=0` **não** remove `libsqlite3.so.0` da imagem oficial PHP — ver [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) §2; aguardar pacote Alpine corrigido.
6. **Recomendação:** manter **NO-GO** de produção; executar C1–C15 em staging 1 com tag `alpine-poc`.

Ver também: [PHP_DEBIAN_VS_ALPINE.md](./PHP_DEBIAN_VS_ALPINE.md), [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md), [PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md).