# NexShape — Tratamento final dos bloqueios de segurança

**Commit de referência (pedido):** `19910db87b1376ec292f54e7ecbc7e64e3904199` (causa raiz SQLite Alpine + staging 1)  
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

## 2. SQLite no PHP Alpine — causa raiz (VPS) e CVE-2026-154739 / CVE-2026-154740

### Evidência VPS — build `alpine-poc-nosqlite` (FATAL confirmado)

| Diagnóstico | Resultado |
|-------------|-----------|
| `sqlite-libs` instalado | **3.54.1-r1** |
| `ldd` `php` / `php-fpm` | dependência **`libsqlite3.so.0`** |
| Configure PHP oficial | `--with-pdo-sqlite=/usr` e `--with-sqlite3=/usr` |
| Extensões carregadas | `sqlite3`, `pdo_sqlite` (upstream + opcional NexShape) |
| `mariadb-client` | **sem** dependência direta de SQLite |
| `apk del --simulate sqlite-libs` | pacote **preservado** (`so:libsqlite3.so.0` requerido pelos binários PHP) |

**Causa raiz:** os bloqueadores Grype em `sqlite-libs` **não** são elimináveis removendo apenas pacotes APK ou omitindo `docker-php-ext-install pdo_sqlite` na camada NexShape. A imagem oficial `php:8.3-*-alpine` já vincula `libsqlite3` em tempo de compilação. Forçar remoção violaria integridade binária e **não** é permitido pela política do projeto.

### Pacote Alpine vs correção upstream (consulta 2026-12-29)

| Item | Detalhe |
|------|---------|
| Pacote runtime | `sqlite-libs` **3.54.1-r1** (branch **3.25-main**); `apk upgrade` **sem** versão superior no repositório estável |
| CVE High (Grype/NVD) | [CVE-2026-154740](https://www.cve.org/CVERecord?id=CVE-2026-154740) — FTS5 `fts5MergePrefixLists()` (afetadas versões **≤ 3.55.0**) |
| | [CVE-2026-154739](https://www.cve.org/CVERecord?id=CVE-2026-154739) — FTS5 `fts5ExprNearIsMatch()` / `pgsz=65536` (≤ 3.55.0) |
| Patches SQLite.org | [2e21a28](https://github.com/sqlite/sqlite/commit/2e21a28e8d6f579abceae3e995797a866e83356e), [2f98790](https://github.com/sqlite/sqlite/commit/2f98790dd224128726c92a5771334d50fbab5f3a) — **após** tag 3.55.0 |
| Alpine **edge** | `sqlite` **3.55.0-r0** ([Alpine packages](https://security.alpinelinux.org/srcpkg/sqlite)) — ainda dentro do intervalo “through 3.55.0” das CVEs; **não** constitui correção verificável para Strict |
| AlmaLinux / Oracle (referência MySQL) | [ELSA-2026-120656](https://linux.oracle.com/errata/) — `sqlite-libs` **3.34.1-13.el9_9** (paralelo ao item MySQL §3) |
| Backport Alpine viável? | **Aguardar** release de segurança Alpine (ex. `3.54.1-r2+` ou `>3.55.0` com patches). Repin manual de APK edge **sem** evidência de segurança = **não** adotado |

**Bloqueador upstream registrado:** mitigação do PHP Alpine POC para **0 High** em `sqlite-libs` depende de **pacote Alpine/SQLite corrigido** ou exceção formal por CVE — **não** de rebuilds repetitivos `nosqlite`.

### Uso real no NexShape

| Contexto | SQLite |
|----------|--------|
| **Produção** | `DB_CONNECTION=mysql` — **sem** engine SQLite em runtime de negócio |
| **PHPUnit / CI** | `sqlite` `:memory:` — runner **GitHub/checkout**, não imagem FPM prod |
| **Código** | Ramos `sqlite` (Pulse, etc.) inativos com MySQL |
| **Exploração FTS5** | Superfície **baixa** com MySQL-only (sem SQL arbitrário em engine SQLite) — **não** substitui correção de pacote para Strict |

### Semântica corrigida — `NEXSHAPE_ALPINE_SQLITE=0`

Controla **somente a camada NexShape** (`sqlite-dev` / `docker-php-ext-install pdo_sqlite` / verificação de extensão na matriz). **Não** remove `sqlite-libs` nem desliga extensões compiladas na imagem oficial.

| | `NEXSHAPE_ALPINE_SQLITE=1` (padrão `alpine-poc`) | `NEXSHAPE_ALPINE_SQLITE=0` |
|--|--------------------------------------------------|------------------------------|
| Instala `sqlite-dev` + `pdo_sqlite` NexShape | Sim | **Não** |
| `sqlite-libs` no runtime | Sim | **Sim** (upstream PHP) |
| Grype High `sqlite-libs` | **2** | **2** (esperado — **não** usar como mitigação scanner) |
| Homologação C1–C15 | **Imagem validada** `alpine-poc` | Não priorizar |

**Decisão:** homologação **imediata** em staging 1 com `nexshape-production-php:alpine-poc`. **Parar** builds experimentais `alpine-poc-nosqlite` como tentativa de zerar CVE.

### Avaliação (não implementada) — PHP compilado `--without-pdo-sqlite` / `--without-sqlite3`

| Fator | Impacto |
|-------|---------|
| Manutenção | Fork do pipeline `docker-library/php` + rebuild por **cada** security release 8.3.x |
| Digests | Perda de paridade com imagens oficiais pinadas (`PHP_CLI_DIGEST` / `PHP_FPM_DIGEST`) |
| Extensões PECL/apk | Revalidar `install-php-extensions-alpine.sh`, musl, `validate-build-arch-alpine.sh` a cada bump |
| CI/CD | Job dedicado de build multi-stage (~15–30 min) antes de qualquer deploy |
| Risco funcional | Regressões sutis (extensões que assumem sqlite presente) |
| **Conclusão** | Custo de manutenção **alto** vs benefício; **só** justificável se Alpine não publicar correção em prazo de negócio **e** exceção de risco for negada |

Não iniciar implementação neste sprint.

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
| `install-php-extensions-alpine.sh` + `Dockerfile.php-alpine` | `NEXSHAPE_ALPINE_SQLITE=0` = só camada NexShape; build **não** remove libsqlite upstream |
| `compose.staging.yaml` + `env.staging.example` + `staging/staging-ops.sh` | Stack staging 1 isolada (rede/volumes/credenciais) |
| `test-phase3-scripts.sh` | Testes mock para compare-php-extensions |
| `STAGING_HOMOLOGATION_PLAN.md` | Plano executável C1–C15 |

---

## 5. Comandos de validação na VPS

```bash
# Stack produção (quatro imagens) — exit 2 esperado enquanto PHP+MySQL reprovam
NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh
grep -E 'operational_|vulnerability_policy' /root/nexshape-security/<tag>/summary.txt

# POC Alpine completa (build + audit + scanner integrado só PHP)
NEXSHAPE_ALPINE_TAG=alpine-poc bash docker/production/validate-alpine-poc.sh
cat /root/nexshape-security/alpine-poc-alpine-poc/validation-summary.txt

# Staging 1 (homologação — não produção)
cp docker/env.staging.example docker/.env.staging
# editar APP_KEY/senhas; ajustar NEXSHAPE_*_IMAGE
bash docker/staging/staging-ops.sh init
bash docker/staging/staging-ops.sh validate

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
| Homologação funcional C1–C15 (staging 1) | ⏳ **prioridade** — [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md) |
| Variante `alpine-poc-nosqlite` | ❌ **invalidada** como mitigação (causa raiz §2) |

---

## 7. Bloqueadores residuais

| Bloqueador | Mitigação possível | Prazo |
|------------|-------------------|-------|
| **2× High `sqlite-libs`** (PHP Alpine) | Pacote **Alpine** `sqlite-libs` com patches oficiais (**>3.55.0** backport ou release corrigida documentada) | **Upstream Alpine/SQLite** — sem rebuilds nosqlite |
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