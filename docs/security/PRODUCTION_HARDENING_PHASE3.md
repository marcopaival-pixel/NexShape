# NexShape — Hardening de produção (Fase 3)

**Referência:** commit `7218ea4182ee7325705e67c0818b348a68ea81f9` (merge PR #4 — amd64/digests).  
**Branch:** `security/production-hardening-phase3`.  
**Escopo:** auditoria Docker PHP/MySQL, remediação segura de superfície, documentação para política Coolify **Strict** (Hostinger VPS).

Componentes **preservados** conforme homologação (sem alteração de digest/base aprovados): `linux/amd64`, PHP 8.3.38 FPM/CLI trixie, Laravel 12.78, Nginx 1.30.9 Alpine 3.24.4, Gosu 1.17 (Go 1.26), Redis endurecido (Fase 2).

---

## 3. Imagem PHP (`docker/production/Dockerfile` → `php-runtime`)

### 3.1. cURL (CLI vs extensão PHP)

| Item | Decisão |
|------|---------|
| Pacote Debian `curl` (binário) | **Removido** — não instalado no runtime; gate no Dockerfile + `validate-build-arch.sh` |
| Extensão PHP `curl` | **Mantida** (`docker-php-ext-install curl`) |
| `libcurl4t64` | **Mantida** — dependência obrigatória de `ext-curl` / Guzzle / webhooks / pagamentos / OpenAI |
| Referências no repo | Nenhum script de `docker/production`, entrypoint, healthcheck ou Artisan usa `/usr/bin/curl` |

**Verificação local (imagem `nexshape-php:phase3-test`):**

```bash
docker run --rm --entrypoint sh nexshape-php:phase3-test -c 'command -v curl || echo absent; php -m | grep ^curl$'
# absent + curl
```

**libcurl / Debian 13:** versão instalada `8.14.1-2+deb13u7` (pós `apt-get upgrade` no build). Grype marca vários CVE como `(won't fix)` no tracker Debian 13 — **não** equivale a “seguro”; é **bloqueador de distro** até backport. Mitigação operacional: manter apenas a biblioteca (sem CLI duplicada), rebuild periódico com bases atualizadas, sem misturar testing/unstable.

### 3.2. Dependências de SO (runtime)

Inventário pós-build (pacotes relevantes do pedido de auditoria):

| Pacote / família | Origem | Runtime essencial? | Ação Fase 3 |
|------------------|--------|--------------------|-------------|
| `linux-libc-dev`, `libc6-dev`, `libc-dev-bin` | PECL redis / `PHPIZE_DEPS` | Não | **Purga explícita** em `install-php-extensions.sh` + teste em `validate-build-arch.sh` |
| `gcc-14-base`, `libgcc-s1`, `libstdc++6` | Base PHP Debian | Sim (runtime GCC base libs) | Manter; CVE Grype `won't fix` — acompanhar Debian security |
| Perl (`perl*`, `libconfig-inifiles-perl`) | `default-mysql-client` → scripts MariaDB | Sim **se** mantiver cliente MySQL | Ver § 3.3 |
| Kerberos (`libkrb5*`, `libgssapi-krb5-2`) | Transitive (MySQL client / libs) | Sim com cliente SQL | Manter |
| `libsqlite3-0` | Transitive (base) | Sim | Manter; CVEs Grype sem fix Debian ainda |
| OpenSSL `3.5.10-1~deb13u1` | Base + HTTPS | Sim | Manter; acompanhar security.debian.org |
| `libxml2` | ext `xml` / Laravel | Sim | Manter |
| `util-linux`, `ncurses*` | Base Debian mínima | Sim | Manter |
| `default-mysql-client` | Dockerfile (apt) | Condicional | Ver § 3.3 |

**Separação build/runtime:** estágios `vendor` (CLI + composer) e `php-runtime` (FPM) já isolados; toolchain de compilação não deve permanecer no FPM (validado por gates).

### 3.3. Cliente MySQL (`/usr/bin/mysql`, `mysqldump`)

| Consumidor | Container | Usa CLI? |
|------------|-----------|----------|
| `docker-entrypoint.sh` | PHP | **Não** — `PDO` via `php -r` |
| Healthchecks compose | PHP / MySQL | **Não** / `mysqladmin` no MySQL |
| `backup:run` (Spatie) + fallback `BackupController::createNativeBackup` | PHP | **Sim** — `mysqldump` no `PATH` |
| `docker/mysql/scripts/*.sh` | Host / MySQL | **Não** no PHP — `docker exec` no serviço MySQL |

**Decisão:** manter `default-mysql-client` no **php-runtime** para backups disparados pelo painel admin (Spatie + fallback nativo). Remover exigiria redesign (dump só via sidecar ou `docker exec` no MySQL) — candidato a **imagem operacional** futura, não bloqueador desta fase.

Scripts de backup de manutenção em VPS devem continuar preferindo o container MySQL ([`PRODUCAO_BACKUP_E_LIBERACAO.md`](./PRODUCAO_BACKUP_E_LIBERACAO.md)).

### 3.4. Grype / Trivy — imagem PHP final

Scan local (Grype container, 2026-12-29, tag `nexshape-php:phase3-test` após purga de `-dev`):

| Severidade | Ocorrências (matches) |
|------------|----------------------|
| Critical | 17 |
| High | 137 |
| Medium | 141 |

**Famílias High/Critical (duplicatas):**

| Família | ~Matches H/C | Notas |
|---------|--------------|-------|
| `libcurl4t64` | 38 | Obrigatório para `ext-curl`; Debian `won't fix` — bloqueador distro |
| `libsqlite3-0` | 7 | Transitive base |
| `libxml2` | 7 | ext XML |
| `perl*` (4 pkgs) | 20 | Cliente MariaDB / `mysqldump` |
| `libkrb5*` | 20 | Cliente MySQL |
| `gcc-14-base` / libs | 3+ | Base toolchain runtime |

**Nginx / Redis:** não reescaneados nesta fase (já aprovados Fase 2). Revalidar no deploy.

Artefato: `.pr-evidence/grype-php-phase3.json` (gitignored — gerar na VPS/CI).

---

## 4. Imagem MySQL (`docker/mysql/Dockerfile.production`)

Base: MySQL **8.4.13**, Oracle Linux **9.9**, digest `sha256:40cbe63f…`.

### Pacotes TLS (pós `microdnf update`)

```
openssl-3.5.10-1.0.1.el9_9.x86_64
openssl-libs-3.5.10-1.0.1.el9_9.x86_64
gnutls-3.8.10-10.el9_9.x86_64
libgcrypt-1.10.0-13.el9_8.x86_64
openssl-fips-provider-3.0.7-11.0.1.el9_8.x86_64
openssl-fips-provider-so-3.0.7-11.0.1.el9_8.x86_64
```

**FIPS ativo:** `/proc/sys/crypto/fips_enabled` **ausente** no container → modo FIPS do kernel **não** está ativo. Providers FIPS RPMs estão presentes como na imagem upstream; **não** instalar variantes `*_fips` por conta do Grype sem ativar FIPS e sem teste MySQL.

### ELSA citados no escopo

| ELSA | Pacote | Versão corrigida no boletim | Relação com imagem |
|------|--------|------------------------------|--------------------|
| [ELSA-2026-50075](https://linux.oracle.com/errata/ELSA-2026-50075.html) | openssl | `[10:3.5.10-1.0.1.el9_9_fips]` e `[1:3.5.1-7]` (changelog misto) | Instalado: **non-FIPS** `1:3.5.10-1.0.1.el9_9` — Grype sugere fix **FIPS** (epoch 10) |
| [ELSA-2026-500743](https://linux.oracle.com/errata/ELSA-2026-500743.html) | openssl | `10:3.5.10-1.0.1.el9_9_fips` | Mesmo padrão FIPS vs non-FIPS |
| [ELSA-2026-50346](https://linux.oracle.com/errata/ELSA-2026-50346.html) | gnutls | `3.8.10-4` / `10:3.8.10-4_fips` | Instalado `3.8.10-10.el9_9` — **release** OL9_9 à frente do changelog `_fips` |
| ELSA-2026-500448 | — | Não localizado em linux.oracle.com | Tratar como possível typo de ID; usar JSON export Coolify como fonte |

**Grype** (`nexshape-mysql:phase3-test`): **7 High**, **16 Medium** (23 matches). High concentrados em `openssl` / `openssl-libs` (3+3) com `fixed_in` apontando para builds **FIPS** — classificar como **falso positivo de variant** somente com evidência:

1. RPM instalado ≠ epoch/release FIPS do advisory.  
2. `microdnf update` já aplicado.  
3. FIPS não ativo — advisory FIPS não é o canal de correção do binário em uso.  
4. Revalidar com Trivy/Grype na VPS após próximo refresh da base `mysql:8.4@digest`.

**Não fazer:** downgrade, instalar `*_fips` indiscriminado, remover `openssl-fips-provider*` sem análise de dependências upstream.

Artefato: `.pr-evidence/grype-mysql-phase3.json`.

---

## 5. Scanner Coolify — «Deploy blocked: The scan could not run»

Isto **não** é reprovação por CVE — o motor **não concluiu** o scan.

Guia detalhado: [`COOLIFY_SCAN_TROUBLESHOOTING.md`](./COOLIFY_SCAN_TROUBLESHOOTING.md).

**Alinhamentos já no repositório (Fase 2/3):**

- Workflow GHCR: `provenance: false`, `sbom: false` (evita falha OCI/attestation no job integrado Docker 29 + Compose 5.8).  
- Script VPS: [`docker/production/scan-production-images.sh`](../../docker/production/scan-production-images.sh) (Syft + Grype nas **quatro** imagens).  
- Política **Strict** mantida — sem desativar scanner.

**Critério de sucesso:** log Coolify mostra scan **terminado** (pass ou fail explícito por CVE), não erro de execução.

---

## 6. Alterações de código (Fase 3)

| Arquivo | Mudança |
|---------|---------|
| `docker/production/Dockerfile` | Remove pacote `curl`; gate anti-CLI |
| `docker/production/install-php-extensions.sh` | Purga `libc6-dev`, `linux-libc-dev`, … após PECL |
| `docker/production/validate-build-arch.sh` | Gates `curl` CLI / `ext-curl` / sem `-dev` |
| `docker/production/validate-production-php-image.sh` | Valida ausência de CLI `curl` |
| `docker/production/scan-production-images.sh` | Reprodução scan 4 imagens |

---

## 7. Próximos passos recomendados (pós-merge)

1. Build compose na VPS com tag única; executar `scan-production-images.sh`.  
2. Deploy Coolify; capturar log completo do scanner.  
3. Se PHP Strict falhar por `libcurl`/`perl`: aceite documentado + ticket Debian/OL OU backlog imagem ops sem `mysqldump` no PHP.  
4. Atualizar digests PHP/MySQL/Nginx **somente** após re-scan e checklist amd64 (`check-php-digest-sources.sh`).