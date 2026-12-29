# NexShape — Hardening de produção (Fase 3)

**Referência:** commit `b4965b5738d18297649be86a8021dce092956485` (merge PR #5).  
**Branch de correção:** `fix/production-hardening-phase3-validation`.  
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

### ELSA citados no escopo (investigação individual)

Validação feita contra páginas Oracle (2026-12-29). **Não** instalar variantes FIPS só porque o Grype lista `fixed_in` com epoch `10`.

| ELSA | Pacote | Evidência no boletim | Imagem NexShape (`microdnf update` + digest homologado) |
|------|--------|----------------------|--------------------------------------------------------|
| [ELSA-2026-50075](https://linux.oracle.com/errata/ELSA-2026-50075.html) | openssl | Changelog misto: entrada `[3.5.1-7.0.1_fips]` (epoch **10**, sufixo Release `_fips`) e entrada `[1:3.5.1-7]` **non-FIPS** para mesma onda de CVEs | RPM instalado: **`openssl-1:3.5.10-1.0.1.el9_9.x86_64`** (epoch 1, **sem** `_fips`) — corresponde ao canal non-FIPS, não ao epoch 10 |
| [ELSA-2026-500743](https://linux.oracle.com/errata/ELSA-2026-500743.html) | openssl | Mesmo padrão FIPS `10:…_fips` vs non-FIPS `1:…` | Idem — comparar NEVR do `rpm -q openssl` na imagem taggeada após rebuild |
| [ELSA-2026-50346](https://linux.oracle.com/errata/ELSA-2026-50346.html) | gnutls | Referências `3.8.10-4` e variantes `_fips` | Instalado típico pós-update: **`3.8.10-10.el9_9`** — release OL9_9; não fazer downgrade para `-4` nem instalar `_fips` sem FIPS ativo |
| ELSA-2026-500448 | — | **Não** publicado em linux.oracle.com (404 / busca vazia) | Tratar ID como **não verificável** até export Coolify ou errata Oracle; **não** criar exceção genérica no scanner |

**Critérios (todos obrigatórios para concluir “não aplicável” a um achado FIPS-only):**

1. `rpm -q` na imagem: epoch/release/arquitetura **≠** linha `_fips` do boletim.  
2. `/proc/sys/crypto/fips_enabled` ausente ou `0` (container padrão).  
3. `microdnf update` já executado no Dockerfile.production.  
4. Trivy **e** Grype reexecutados com `scan-production-images.sh` — divergência documentada em `scanner-diff.txt`, **sem** descartar CVE só porque um motor omitiu.

**Não fazer:** downgrade, instalar `*_fips` indiscriminado, exceção blanket no Grype, remover `openssl-fips-provider*` sem análise upstream.

Artefato: `.pr-evidence/grype-mysql-phase3.json`.

---

## 5. Scanner Coolify — «Deploy blocked: The scan could not run»

Isto **não** é reprovação por CVE — o motor **não concluiu** o scan.

Guia detalhado: [`COOLIFY_SCAN_TROUBLESHOOTING.md`](./COOLIFY_SCAN_TROUBLESHOOTING.md).

**Alinhamentos já no repositório (Fase 2/3):**

- Workflow GHCR: `provenance: false`, `sbom: false` (evita falha OCI/attestation no job integrado Docker 29 + Compose 5.8).  
- Script VPS: [`docker/production/scan-production-images.sh`](../../docker/production/scan-production-images.sh) — SBOM CycloneDX integral, Grype no SBOM, Trivy na imagem, relatórios em `/root/nexshape-security/<tag>/`, digests fixados Syft/Grype/Trivy, sem `head`/`tail` nos artefatos salvos.  
- Política **Strict** mantida — sem desativar scanner.

**Critério de sucesso:** log Coolify mostra scan **terminado** (pass ou fail explícito por CVE), não erro de execução.

---

## 6. Alterações de código (Fase 3)

| Arquivo | Mudança |
|---------|---------|
| `docker/production/Dockerfile` | Remove pacote `curl`; gate anti-CLI |
| `docker/production/install-php-extensions.sh` | Purga condicional (`dpkg-query`), validação `ldd` + `ext-curl`, sem `2>/dev/null \|\| true` em `apt-get purge` |
| `docker/production/validate-build-arch.sh` | Fail-fast: `php-fpm -t`, Laravel, mysql client, `ldd`, `dpkg-query` para `-dev` |
| `docker/production/validate-production-php-image.sh` | Host amd64 + script embutido + `artisan --version` (sem mascarar falhas) |
| `docker/production/scan-production-images.sh` | Syft SBOM JSON + Grype + Trivy + diff scanners + resumo |
| `docker/production/test-phase3-scripts.sh` | `bash -n`, ShellCheck opcional, mocks operacionais |

---

## 7. Próximos passos recomendados (pós-merge)

1. Build compose na VPS com tag única; executar `scan-production-images.sh`.  
2. Deploy Coolify; capturar log completo do scanner.  
3. Se PHP Strict falhar por `libcurl`/`perl`: aceite documentado + ticket Debian/OL OU backlog imagem ops sem `mysqldump` no PHP.  
4. Atualizar digests PHP/MySQL/Nginx **somente** após re-scan e checklist amd64 (`check-php-digest-sources.sh`).