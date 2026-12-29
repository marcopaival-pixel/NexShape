# NexShape — Tratamento final dos bloqueios de segurança

**Commit de referência (pedido):** `2df80dd092a8d0a2b8138aed84ff1ce0df818fbf` (documentação alinhada ao estado do repositório em 2026-12-29)  
**Fonte primária:** evidências reais da VPS + export Coolify 2026-12-29  
**Escopo:** bloqueios residuais do scanner Strict e preparação de homologação — **sem** nova fase genérica de hardening.

---

## 1. Evidências consolidadas (VPS)

### Scanner integrado (`scan-production-images.sh`)

| Campo | Valor VPS |
|-------|-----------|
| `operational_scan_failed` | **no** |
| `operational_failure_events` | **0** |
| `vulnerability_policy_failures` | **2** |
| Exit code global | **2** (reprovação de política, não erro operacional) |

Interpretação: **duas imagens** reprovam Grype `--fail-on high` e/ou Trivy `HIGH,CRITICAL` — na prática **PHP (Alpine POC com 2× High `sqlite-libs`)** e **MySQL (7× High Grype, Trivy 0 H/C)**. Nginx e Redis **não** entram na contagem de política.

### PHP Alpine (`nexshape-production-php:alpine-poc`)

| Critério | Evidência |
|----------|-----------|
| Build amd64 | Aprovado |
| PHP | 8.3.38, 64-bit, musl |
| PHP-FPM | `php-fpm -t` aprovado |
| Laravel | **12.78.0** |
| Extensões obrigatórias | **22** presentes |
| OPcache | Instalado e configurado |
| Tamanho | **741320643** bytes |
| Grype | **0** Critical, **2** High, 15 Medium, 1 Low |
| Trivy | **0** Critical, **0** High, 1 Low |
| `composer audit` | **0** advisories (via `validate-alpine-poc.sh`) |

### MySQL (`nexshape-production-mysql`)

| Motor | Contagens |
|-------|-----------|
| Grype | 0 Critical, **7** High, 16 Medium, 1 Low |
| Trivy | 0 Critical, **0** High, 1 Low |

### Nginx / Redis

| Imagem | Grype | Trivy |
|--------|-------|-------|
| Nginx | Aprovado | Aprovado |
| Redis | 2 Low | Aprovado |

### PHP Debian (produção atual — referência)

Permanece bloqueador dominante (centenas de H/C em distro Trixie); POC Alpine é caminho de mitigação, **não** deployado.

---

## 2. SQLite no PHP Alpine — CVE-2026-154739 / CVE-2026-154740

### Pacote e correção oficial

| Item | Detalhe |
|------|---------|
| Pacote | `sqlite-libs` **3.54.1-r1** (Alpine **3.25.1**); `apk upgrade` sem versão corrigida em 2026-12-29 |
| Biblioteca | `/usr/lib/libsqlite3.so.3.54.1` |
| CVE High (Grype) | [CVE-2026-154740](https://nvd.nist.gov/) — heap overflow FTS5 `fts5MergePrefixLists()` (≤ 3.55.0) |
| | [CVE-2026-154739](https://nvd.nist.gov/) — heap overflow FTS5 `fts5ExprNearIsMatch()` / `pgsz=65536` (≤ 3.55.0) |
| Fix upstream | [2e21a28](https://github.com/sqlite/sqlite/commit/2e21a28e8d6f579abceae3e995797a866e83356e), [2f98790](https://github.com/sqlite/sqlite/commit/2f98790dd224128726c92a5771334d50fbab5f3a) — **> 3.55.0**; **sem** pacote Alpine estável ainda |

### Uso real no NexShape

| Contexto | SQLite |
|----------|--------|
| **Produção** | `DB_CONNECTION=mysql` — **sem** engine SQLite em runtime |
| **PHPUnit / CI** | `sqlite` `:memory:` (`phpunit.xml`, workflows GitHub) |
| **Código** | Ramos `getDriverName() === 'sqlite'` (Pulse, dashboards) — inativos com MySQL |

### Extensão PHP oficial / transitivas

- `pdo_sqlite` é compilada via `docker-php-ext-install` com `sqlite-dev` → puxa `sqlite-libs` no runtime.
- A imagem base `php:*-alpine` **não** exige SQLite para FPM; dependência é **escolha NexShape** (extensão + CI).

### Variante experimental sem SQLite (produção)

Build **opcional** (não altera tag `alpine-poc` padrão):

```bash
docker build --platform linux/amd64 \
  -f docker/production/Dockerfile.php-alpine \
  --target php-runtime \
  --build-arg NEXSHAPE_ALPINE_SQLITE=0 \
  -t nexshape-production-php:alpine-poc-nosqlite .
```

| | Com SQLite (padrão) | `NEXSHAPE_ALPINE_SQLITE=0` |
|--|-------------------|----------------------------|
| `pdo_sqlite` | Sim | **Não** |
| `sqlite-libs` | Sim | **Não** (verificação no install script) |
| CI / `php artisan test` na imagem | Sim | **Não** — testes permanecem em CI Debian/checkout |
| Grype High `sqlite-libs` | **2** | **Esperado 0** High neste pacote (revalidar na VPS) |

**Decisão:** manter SQLite na imagem **de testes/POC completa**; usar variante `nosqlite` apenas após homologação C1–C15 se a política Strict exigir zero High antes de substituir Debian.

---

## 3. MySQL — classificação dos 7× High (Grype)

Verificação cruzada: `rpm -q` na imagem taggeada, [Oracle Linux Errata](https://linux.oracle.com/errata/), Trivy (0 H/C na VPS).

| # | ID / pacote | NEVR instalado (típico pós-`microdnf update`) | `fixed_in` Grype (resumo) | Classificação | Evidência |
|---|-------------|-----------------------------------------------|---------------------------|---------------|-----------|
| 1 | **ELSA-2026-120656** / `sqlite-libs` | `3.34.1-12.el9_9` | `0:3.34.1-13.el9_9` | **Sem correção aplicada na imagem** até rebuild com RPM `13` | Errata Oracle non-FIPS; **aplicável** ao servidor MySQL (SQLite embutido no cliente/libs OL) |
| 2 | **ELSA-2026-121299** / `shadow-utils` | `2:4.9-17.el9` | `2:4.9-17.el9_9.1` | **Corrigível por rebuild** (`microdnf update` / imagem upstream) | Release `el9_9.1` no boletim |
| 3 | **ELSA-2026-50075** / `openssl` | `1:3.5.10-1.0.1.el9_9` | `10:3.5.1-7.0.1.el9_7_fips` | **Não aplicável** (mismatch FIPS epoch 10) | [ELSA-2026-50075](https://linux.oracle.com/errata/ELSA-2026-50075.html) |
| 4 | **ELSA-2026-500743** / `openssl` + `openssl-libs` | idem non-FIPS | `10:3.5.10-1.0.1.el9_9_fips` | **Não aplicável** (variante `_fips`) | [ELSA-2026-500743](https://linux.oracle.com/errata/ELSA-2026-500743.html) |
| 5 | **ELSA-2026-500448** / `openssl` | idem | `10:3.5.8-2.0.1.el9_8_fips` | **Inconclusiva** | ID **não** localizado em linux.oracle.com — tratar como dado Grype até errata pública |
| 6 | **ELSA-2026-50346** / `gnutls` | `3.8.10-10.el9_9` | `10:3.8.10-4.el9_8_fips` | **Não aplicável** / possível **backport já superior** no canal non-FIPS | Não instalar RPM `_fips`; FIPS kernel inativo |
| 7 | (contagem Grype) | — | — | Mix **1–2 aplicáveis** + **4–5 FIPS/mismatch** + **1 inconclusiva** | Trivy **0** High corrobora baixa confiança em exploração crítica |

**Ações permitidas:** rebuild periódico MySQL oficial 8.4 + `microdnf update` no Dockerfile (já previsto); **não** instalar pacotes `_fips` indiscriminados; **não** trocar por MariaDB.

**Ações proibidas:** exclusão genérica no Grype; downgrade de NEVR.

---

## 4. Correções implementadas (repositório)

| Artefato | Correção |
|----------|----------|
| `compare-php-extensions.sh` | Normaliza `Zend OPcache` → `opcache`; `[FAIL]` quando extensão ausente em **ambas** as imagens |
| `validate-alpine-poc.sh` | Exit codes após `set +e`; aborta se build falhar (não reusa tag); reutiliza `scan-production-images.sh` via `NEXSHAPE_SCAN_IMAGES`; separa falha operacional vs reprovação (exit 2); `composer audit` com log em `composer-audit.txt` |
| `scan-production-images.sh` | `NEXSHAPE_SCAN_IMAGES` (lista opcional) para scan de uma imagem na POC |
| `install-php-extensions-alpine.sh` + `Dockerfile.php-alpine` | `NEXSHAPE_ALPINE_SQLITE=0` variante experimental |
| `test-phase3-scripts.sh` | Testes mock para compare-php-extensions |
| `STAGING_HOMOLOGATION_PLAN.md` | Plano de homologação isolada |

---

## 5. Comandos de validação na VPS

```bash
# Stack produção (quatro imagens) — exit 2 esperado enquanto PHP+MySQL reprovam
NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
grep -E 'operational_|vulnerability_policy' /root/nexshape-security/<tag>/summary.txt

# POC Alpine completa (build + audit + scanner integrado só PHP)
NEXSHAPE_ALPINE_TAG=alpine-poc bash docker/production/validate-alpine-poc.sh
cat /root/nexshape-security/alpine-poc-alpine-poc/validation-summary.txt

# Variante sem SQLite (experimental)
docker build --platform linux/amd64 -f docker/production/Dockerfile.php-alpine \
  --target php-runtime --build-arg NEXSHAPE_ALPINE_SQLITE=0 \
  -t nexshape-production-php:alpine-poc-nosqlite .
NEXSHAPE_SCAN_IMAGES=nexshape-production-php:alpine-poc-nosqlite \
  NEXSHAPE_SCAN_REPORT_DIR=/root/nexshape-security/alpine-nosqlite \
  bash docker/production/scan-production-images.sh

# MySQL — evidência RPM
docker run --rm --entrypoint rpm nexshape-production-mysql:<tag> -q openssl gnutls sqlite-libs shadow-utils
```

---

## 6. Testes executados e pendentes

| Teste | Estado |
|-------|--------|
| Build PHP Alpine VPS | ✅ |
| Scanner integrado operacional | ✅ (`operational_failure_events=0`) |
| Grype/Trivy PHP Alpine | ✅ registrado |
| `composer audit` | ✅ 0 advisories |
| `test-phase3-scripts.sh` (dev/WSL) | ⏳ reexecutar após merge |
| Homologação funcional C1–C15 | ⏳ ver [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md) |
| Variante `alpine-poc-nosqlite` scan | ⏳ VPS |

---

## 7. Bloqueadores residuais

| Bloqueador | Mitigação possível | Prazo |
|------------|-------------------|-------|
| **2× High `sqlite-libs`** (PHP Alpine) | Alpine package > 3.55 **ou** runtime `NEXSHAPE_ALPINE_SQLITE=0` após homologação | Aguardar upstream / homologação |
| **7× High Grype MySQL** | Rebuild com `shadow-utils` `el9_9.1`, `sqlite-libs` `13`; documentar FIPS como N/A | Próximo rebuild imagem MySQL |
| **PHP Debian produção** | DSA Debian / migração Alpine pós C1–C15 | Fora deste sprint |
| **ELSA-2026-500448** | Errata Oracle pública | Inconclusivo |

---

## 8. Decisão GO / NO-GO

| Escopo | Veredito | Fundamentação |
|--------|----------|---------------|
| **Deploy produção Coolify Strict (Compose atual)** | **NO-GO** | `vulnerability_policy_failures=2`; PHP Alpine ainda 2 High; Debian ainda bloqueador se em uso |
| **Nginx / Redis** | **GO técnico** scanner | Sem H/C |
| **MySQL** | **CONDICIONAL** | Trivy limpo; Grype 7 H — maioria FIPS/mismatch, 1–2 RPM atualizáveis |
| **POC Alpine → produção** | **NO-GO** até | Homologação C1–C15 + política 0 High **ou** exceção formal por CVE |
| **Homologação staging isolada** | **GO preparação** | Plano publicado; sem tocar volumes/APP_KEY/credenciais prod |

---

## 9. Restrições respeitadas

Não alterados neste entregável: `APP_KEY`, credenciais, domínio, volumes definitivos, backups, Compose de produção, Nginx/Redis aprovados, política Strict Coolify, scanner de produção (apenas extensão opcional `NEXSHAPE_SCAN_IMAGES`). Sem deploy prod, migrations prod, `docker prune`, ou exclusões genéricas de CVE.