# PHP Debian (trixie) vs Alpine 3.25 — comparativo técnico

**Baseline Debian:** imagem `nexshape-production-php` buildada a partir de `docker/production/Dockerfile` (commit de referência produção `112eb82` / auditoria VPS 2026-12-29).  
**POC Alpine:** `docker/production/Dockerfile.php-alpine` → `nexshape-production-php:alpine-poc`.

---

## 1. Base e libc

| Aspecto | Debian trixie (glibc) | Alpine 3.25 (musl) |
|---------|------------------------|---------------------|
| Imagens oficiais | `php:8.3-*-trixie` + digests homologados | `php:8.3-*-alpine` + digests homologados |
| PHP patch (POC) | 8.3.38 (digests 2026-12-29) | 8.3.38 |
| libc | glibc (`ld-linux-x86-64`) | musl (`libc.musl-x86_64.so.1`) |
| Gestor pacotes runtime | `apt-get` + `dpkg` | `apk` |
| Upgrade no Dockerfile | `apt-get upgrade` | `apk upgrade --no-cache` |
| Purge toolchain | `install-php-extensions.sh` + `NEXSHAPE_PURGE_PHP_BUILD_DEPS=1` | `install-php-extensions-alpine.sh` (equivalente) |

**Implicação:** extensões `.so` **não são intercambiáveis** entre imagens; cada base recompila no build.

### 1.1. UID/GID `www-data` e volumes (sem `chmod 777`)

| Imagem (oficial) | Utilizador app | UID:GID | Notas |
|------------------|----------------|---------|--------|
| `php:8.3-fpm-bookworm` / trixie (Debian prod.) | `www-data` | **33:33** | `COPY --chown=www-data:www-data` no Dockerfile |
| `php:8.3-fpm-alpine` (POC) | `www-data` | **82:82** | Mesmo nome, **IDs diferentes** — não assumir paridade com Debian |
| `nginx:stable-alpine` (web prod.) | workers `nginx` | **101:101** | Master pode correr como root; ficheiros estáticos precisam de leitura para `nginx` ou `o+r` |

**Volumes partilhados (`storage/`, `bootstrap/cache/`):**

1. O `docker-entrypoint.sh` corre como **root** no arranque, executa `chown -R www-data:www-data storage bootstrap/cache` e só depois `gosu www-data` — adequado a **BusyBox/Alpine e Debian** sem `chmod 777`.
2. Ao alternar **Debian → Alpine** na mesma volume bind-mount, o entrypoint re-atribui dono a `www-data` (82 no Alpine). Não misturar stacks com UIDs hard-coded no compose sem este entrypoint.
3. **Nginx** não escreve em `storage/`; precisa ler `public/` e assets publicados. O vendor na imagem PHP usa `www-data`; garantir permissões de leitura para o UID/GID do worker Nginx (tipicamente `755` em diretórios e `644` em ficheiros após deploy, ou grupo comum) — não alterado nesta POC.
4. Evitar `user: "33:33"` na imagem Alpine (quebraria `www-data` local 82:82). Preferir entrypoint + dono semântico `www-data`.

---

## 2. Extensões PHP

Instalação Debian: `docker/production/install-php-extensions.sh`  
Instalação Alpine: `docker/production/install-php-extensions-alpine.sh`

Comparação automática:

```bash
bash docker/production/compare-php-extensions.sh \
  nexshape-production-php:112eb82 \
  nexshape-production-php:alpine-poc
```

| Extensão / capacidade | Debian (script) | Alpine (script) | Notas |
|-----------------------|-----------------|-----------------|-------|
| bcmath, curl, exif, fileinfo, gd, intl, mbstring, opcache, pcntl | `docker-php-ext-install` | idem | gd: freetype+jpeg |
| pdo_mysql, redis | idem + PECL redis | idem | |
| xml → dom, SimpleXML, xmlreader, xmlwriter | xml ext | xml ext | |
| pdo_sqlite | Não explícito no script Debian* | `pdo_sqlite` + `sqlite-dev` | *Debian pode carregar via build upstream; Alpine exige `sqlite-dev` |
| openssl, sodium, mysqlnd, PDO | Core / bundled | Core / bundled | |
| zip | `libzip` (trixie `libzip5`) | `libzip` Alpine | |

**Verificação build-time Debian:** `validate-build-arch.sh` (lista ligeiramente menor que a canônica do compare).  
**Alpine:** `validate-build-arch-alpine.sh` (lista alinhada ao requisito da POC).

---

## 3. Cliente MySQL / backup

| | Debian | Alpine POC |
|---|--------|------------|
| Pacote | `default-mysql-client` (MariaDB client Debian) | `mariadb-client` |
| Binários | `mysql`, `mysqldump` | `mysql`, `mysqldump` |
| Uso app | Spatie Backup, `BackupController::createNativeBackup` | Preservado |
| Servidor DB | **MySQL 8.4** (imagem OL9) | **Inalterado** |

**Pendente (staging):** autenticação (`caching_sha2_password`, TLS `--ssl-mode`), charset UTF-8, consistência `mysqldump` com flags usadas pelo Laravel/Spatie.

**Não fazer:** trocar servidor MySQL por MariaDB; instalar RPMs FIPS no MySQL (ver §5).

---

## 4. cURL / hardening

| | Debian | Alpine |
|---|--------|--------|
| Runtime lib | `libcurl4` | `libcurl` |
| CLI | `apt-get purge curl` | `apk del curl`; `rm -f /usr/bin/curl` (libcurl empacota o binário) |
| PHP | `ext-curl` obrigatório | `ext-curl` obrigatório |

---

## 5. Gosu / utilizador

| | Debian | Alpine |
|---|--------|--------|
| Drop privileges | `gosu` (build estático Go) | Mesmo stage `gosu-builder` |
| Utilizador app | `www-data` | `www-data` (imagem oficial PHP) |
| Entrypoint | `docker-entrypoint.sh` partilhado | Idem |

---

## 6. Vulnerabilidades (scanner)

Contagens **authoritative** na VPS com mesmas versões Syft/Grype/Trivy que `scan-production-images.sh`.

### Baseline Debian PHP (`112eb82`) — auditoria VPS 2026-12-29

| Motor | Critical | High |
|-------|----------|------|
| Grype | **17** | **133** |
| Trivy | **1** | **76** |

Principais famílias: pacotes Debian (`libxml2`, `libcurl4t64`, toolchain residual), não Laravel `vendor`.

### Alpine POC — `nexshape-production-php:alpine-poc`

| Motor | Critical | High |
|-------|----------|------|
| Grype (dev local 2026-12-29, imagem `alpine-poc`) | **0** (amostra JSON) | **2** (`sqlite-libs` FTS5 — exige `pdo_sqlite`) |
| Trivy (dev local 2026-12-29, `0.77.0`, HIGH+CRITICAL) | **0** | **0** (alpine 3.25.1 + gosu + vendor) |
| Grype / Trivy (VPS authoritative) | _pendente_ | _pendente_ |

O scan local **não substitui** a VPS; confirma ordem de grandeza muito menor que Debian, com novo foco em **SQLite** (extensão `pdo_sqlite`) e **tar** (Medium).

Preencher após:

```bash
NEXSHAPE_ALPINE_TAG=alpine-poc bash docker/production/validate-alpine-poc.sh
```

**Regra:** sem exclusões genéricas; comparar SBOM (`syft`) e contagem por severidade lado a lado.

---

## 7. Tamanho e dependências

| Métrica | Debian (ref.) | Alpine POC (build dev 2026-12-29) |
|---------|----------------|--------------------------------------|
| `docker images` | Medir `112eb82` na VPS | ~758 MB |
| Pacotes OS | dpkg (Perl stack possível via mysql client) | apk (~51 pacotes pós-purge no runtime) |

Desempenho (latência FPM, OPcache hit, cold start): **pendente** — benchmark só em staging com carga representativa.

---

## 8. MySQL servidor — investigação FIPS (paralela, inalterada)

Os **7 High** Grype na imagem **MySQL** (não PHP) ligam-se a advisories Oracle **FIPS** vs RPM non-FIPS `1:3.5.10-1.0.1.el9_9`:

| ELSA | Evidência Oracle | Decisão NexShape |
|------|------------------|------------------|
| [ELSA-2026-50075](https://linux.oracle.com/errata/ELSA-2026-50075.html) | `fixed_in` epoch 10 `*_fips` ≠ NEVR instalado | Não aplicável — não instalar RPM `_fips` |
| [ELSA-2026-500743](https://linux.oracle.com/errata/ELSA-2026-500743.html) | Idem | Idem |
| [ELSA-2026-50346](https://linux.oracle.com/errata/ELSA-2026-50346.html) | gnutls `_fips` vs `3.8.10-10.el9_9` | Manter canal non-FIPS |
| ELSA-2026-500448 | Sem errata em linux.oracle.com | Não verificável — sem exceção scanner |

Trivy na VPS: **0** High/Critical no MySQL. Esta POC **não** altera a imagem MySQL.

---

## 9. O que a POC não muda

- `docker/production/Dockerfile` (produção Debian)
- `docker-compose` / Coolify compose de produção
- Nginx, Redis, volumes, credenciais, `APP_KEY`, domínio
- Migrations/deploy em produção

Troca do Dockerfile principal só após: scans VPS favoráveis **e** matriz funcional em [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md) completa.