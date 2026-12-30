# Matriz de validação — PHP Alpine POC

**Imagem POC:** `nexshape-production-php:alpine-poc`  
**Imagem staging 1 homologada (VPS):** `nexshape-production-php:alpine-90b43eb` — commit empacotado `90b43eb1a448c98897c519cf1cf41464129de0c2`, digest `sha256:9fc53a47db63099e8185c0c3882ed8f7ede624d41af4d3098f9aa066d8c7a7b3`, 742669126 bytes, `linux/amd64` (**autorização exclusiva homologação isolada** — allowlist `validate-compose-config.py`; rollback `alpine-e0cadb9` / `alpine-poc`).  
**Rollback anterior:** `nexshape-production-php:alpine-e0cadb9` — commit `e0cadb9`, digest `sha256:9c635acd…50db0` (permanece na allowlist).  
**Branch:** `security/poc-php-alpine-production`  
**Commit de referência (ajustes pontuais):** `e4a04f5b8d8bfc44d74ee7011c4a64d3ed2ea104`  
**Ambiente alvo dos testes funcionais:** staging / compose de teste (nunca produção Coolify com Strict em NO-GO).

Legenda: ✅ executado · ⏳ pendente · 🚫 fora do escopo desta POC

---

## A. Build e imagem

| ID | Critério | Como validar | Status |
|----|----------|--------------|--------|
| A1 | Build `linux/amd64` | `docker build -f docker/production/Dockerfile.php-alpine --target php-runtime` | ✅ Dev **2026-12-29** (rebuild pós-correções; ~7,8 min) |
| A2 | Digests CLI ≠ FPM | Args no Dockerfile; `resolve-php-alpine-digests.sh` | ✅ |
| A3 | `validate-build-arch-alpine.sh` | Automático no build + `docker run … nexshape-validate-build-arch.sh` | ✅ build-time + `docker run` |
| A4 | `php-fpm -t` | Incluído em A3 | ✅ |
| A4b | `nexshape-validate-php-fpm-runtime.sh` | Arranque real FPM (root→gosu, `:9000`, FastCGI) — ver [PHP_FPM_EXIT_78.md](./PHP_FPM_EXIT_78.md) | ✅ build + CI |
| A5 | Laravel 12.78.0 no vendor | A3 (`InstalledVersions`) | ✅ |
| A6 | Sem `/usr/bin/curl`; **ext-curl** + libcurl | A3 + purge condicional `apk info -e curl` | ✅ (`curl` APK removido no build log; módulos `curl` presentes) |
| A7 | `gosu` amd64 | A3 (`file` só no build; **ELF magic** em runtime sem `file`) | ✅ |
| A8 | Compare extensões vs Debian | `compare-php-extensions.sh` | ⏳ VPS (imagem `112eb82` ausente no dev Windows) |
| A9 | Diretórios `storage/framework/*` sem brace expansion | `mkdir -p` explícito (POSIX `/bin/sh`) | ✅ `cache/data`, `sessions`, `views`, `testing`, `logs` |

**Evidência A1 (dev):** imagem `758124789` bytes (~758 MB); estágio final `51` pacotes APK após purge.

---

## B. Segurança (scanner)

| ID | Critério | Como validar | Status |
|----|----------|--------------|--------|
| B1 | Syft SBOM | `validate-alpine-poc.sh` → `integrated-scan/` | ✅ VPS **2026-12-29** (scanner integrado) |
| B2 | Grype (sem exclusões genéricas) | idem | ✅ VPS **2026-12-29** `alpine-90b43eb` — **0 Critical, 2 High, 15 Medium** (`sqlite-libs` + demais); mesma ordem que `alpine-e0cadb9` |
| B3 | Trivy HIGH/CRITICAL | idem | ✅ VPS `alpine-90b43eb` — **0** High/Critical, exit 0 |
| B4 | Comparar contagens vs `112eb82` | Relatórios em `/root/nexshape-security/alpine-poc-*` | ⏳ export side-by-side Debian ref |
| B5 | `composer audit` | `validate-alpine-poc.sh` (`docker cp` + `composer:2`) | ✅ Dev **2026-12-29** — *No security vulnerability advisories found* |
| B6 | Scanner integrado produção | `scan-production-images.sh` inalterado | 🚫 POC não substitui as 4 imagens prod |

**Motores (homologados):** Grype `anchore/grype@sha256:621d56d1…`, Trivy `0.77.0@sha256:6c905f47…`.

---

## B.1. Investigação `sqlite-libs` (2× High Grype)

| Campo | Valor |
|-------|--------|
| Pacote | `sqlite-libs` **3.54.1-r1** (Alpine **3.25.1**, `apk upgrade` sem versão mais nova em 2026-12-29) |
| Biblioteca | `/usr/lib/libsqlite3.so.3.54.1` |
| CVE High (Grype) | **CVE-2026-154740** — heap overflow FTS5 `fts5MergePrefixLists()` (≤ 3.55.0) |
| | **CVE-2026-154739** — heap overflow FTS5 `fts5ExprNearIsMatch()` / `pgsz=65536` (≤ 3.55.0) |
| Correção upstream | Commits SQLite [2e21a28](https://github.com/sqlite/sqlite/commit/2e21a28e8d6f579abceae3e995797a866e83356e), [2f98790](https://github.com/sqlite/sqlite/commit/2f98790dd224128726c92a5771334d50fbab5f3a); fix **> 3.55.0** — **ainda não empacotado** no Alpine 3.25 estável |
| Uso NexShape | **Produção:** `DB_CONNECTION=mysql`. **PHPUnit:** `sqlite` `:memory:` (`phpunit.xml`). **Código:** ramos `getDriverName() === 'sqlite'` em dashboards/migrations Pulse |
| Remover `pdo_sqlite`? | **Não** — necessário para testes Laravel e extensão canônica em `compare-php-extensions.sh` |
| Aplicabilidade operacional | FTS5 exige índices FTS5 e ficheiro/SQL controlado pelo atacante; em produção com MySQL o risco residual concentra-se em **import de `.sqlite` não confiável** ou uso futuro de SQLite em disco — **não** em tráfego HTTP normal |
| Medium adicionais Grype | Várias CVE-2026-154/156* no mesmo pacote; `tar` 1.35-r5 (Medium) — separado de SQLite |

**Trivy** não reporta High/Critical no layer OS Alpine na mesma imagem (divergência de feeds esperada; VPS deve registar ambos).

---

## C. Compatibilidade funcional (aplicação)

Executar contra stack de **teste** (MySQL 8.4 + Redis + Nginx existentes), substituindo **apenas** o serviço PHP pela imagem POC.

| ID | Área | Casos mínimos | Status |
|----|------|---------------|--------|
| C1 | Autenticação / autorização | Login web, políticas, gates | ⏳ |
| C2 | Multiempresa | Troca de tenant, isolamento dados | ⏳ |
| C3 | APIs web + mobile | Rotas críticas + tokens | ⏳ |
| C4 | Mercado Pago / Asaas | Webhook + cobrança sandbox | ⏳ |
| C5 | Finance Hub / SSO | Fluxo OAuth/SAML configurado | ⏳ |
| C6 | Integrações IA | Chamadas configuradas em `.env` test | ⏳ |
| C7 | Upload / imagens (GD, EXIF) | Upload + thumbnail | ⏳ |
| C8 | Geração PDF | Documento com fontes embutidas | ⏳ |
| C9 | Filas / scheduler | `queue:work`, `schedule:work`, heartbeat | ⏳ |
| C10 | Reverb / WebSockets | `reverb:start` + heartbeat | ⏳ |
| C11 | HTTPS / certificados | cURL TLS para APIs externas | ⏳ |
| C12 | Redis | Cache, filas, sessões | ⏳ |
| C13 | Backup / restore | `backup:run` + restore em DB test | ⏳ |
| C14 | UTF-8, timezone, `intl` | Locales pt-BR, acentuação | ⏳ |
| C15 | Testes automatizados Laravel | `php artisan test` (`.env.testing`) | ⏳ |

**Smoke dev (2026-12-29):** `php artisan about` com `APP_KEY` dummy + `DB_CONNECTION=sqlite` + `DB_DATABASE=:memory:` — Laravel **12.78.0**, PHP **8.3.38**, timezone **America/Sao_Paulo**, locale **pt_BR**.

---

## D. MySQL client (container PHP)

| ID | Critério | Comando / nota | Status |
|----|----------|----------------|--------|
| D1 | `mysqldump` no PATH | `docker run … which mysqldump` | ✅ (build) |
| D2 | Dump lógico completo | Flags Spatie / native backup | ⏳ staging |
| D3 | TLS | `mysqldump --ssl-mode=REQUIRED` (se usado) | ⏳ |
| D4 | Auth plugin MySQL 8.4 | User app real em DB test | ⏳ |
| D5 | Charset UTF-8 | Restore com acentuação | ⏳ |

---

## E. MySQL servidor — FIPS (investigação paralela)

| ID | Critério | Status |
|----|----------|--------|
| E1 | 7× High Grype classificados (FIPS vs NEVR) | Documentado em `PRODUCTION_HARDENING_PHASE3.md` / `RESIDUAL_VULNERABILITY_ANALYSIS.md` |
| E2 | Evidência Oracle por ELSA | ✅ links oficiais |
| E3 | Instalar RPM `_fips` | 🚫 reprovado sem FIPS ativo |

---

## F. Comandos úteis (staging / dev)

```bash
export NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-poc

docker run --rm --entrypoint /usr/local/bin/nexshape-validate-build-arch.sh "$NEXSHAPE_PHP_IMAGE"

docker run --rm -e APP_KEY=base64:... -e DB_CONNECTION=sqlite -e DB_DATABASE=:memory: \
  "$NEXSHAPE_PHP_IMAGE" php artisan about
```

---

## G. Critério de saída da POC

Inalterado — ver histórico neste ficheiro e `PRODUCTION_RELEASE_DECISION.md`.

---

## H. Ajustes pontuais (pós `e4a04f5`) — checklist

| # | Item | Resultado |
|---|------|-----------|
| 1 | `apk del curl` sem mascarar falhas na cadeia `RUN` | ✅ `if apk info -e curl; then apk del …; fi` — sem `\|\| true` no `&&` global |
| 2 | `mkdir` storage sem brace expansion | ✅ caminhos explícitos no estágio `php-runtime` |
| 3 | `validate-build-arch-alpine.sh` sem pacote `file` | ✅ fallback **ELF** via `od`; build instala `file` só para validação e remove |
| 4 | `docker-entrypoint.sh` + Alpine/BusyBox/musl | ✅ `#!/bin/sh`, POSIX (`set -eu`, `gosu`, `case`, sem bashismos); smoke `artisan about` OK |
| 5 | UID/GID volumes | ✅ documentado em [PHP_DEBIAN_VS_ALPINE.md](./PHP_DEBIAN_VS_ALPINE.md) §1.1 |
| 6 | CVE `sqlite-libs` | ✅ §B.1 — manter `pdo_sqlite` |
| 7 | `validate-alpine-poc.sh` contabiliza falhas | ✅ falhas operacionais vs `policy_reprovals`; scanner integrado; build aborta se falhar |
| 7b | Variante `NEXSHAPE_ALPINE_SQLITE=0` | ⚠️ só camada NexShape; **não** zera Grype — ver SECURITY_FINAL_BLOCKERS §2 |
| 8 | Evidências neste ficheiro | ✅ rebuild + scanners + smoke |

**Não modificado (pedido):** Dockerfile Debian, Compose prod., MySQL/Nginx/Redis, scanner integrado, credenciais, deploy, migrations, prune.

---

## I. Comandos reprodutíveis (dev 2026-12-29)

```bash
# Build
docker build --platform linux/amd64 \
  -f docker/production/Dockerfile.php-alpine \
  --target php-runtime \
  -t nexshape-production-php:alpine-poc .

# Validação completa (ideal: VPS Linux)
NEXSHAPE_ALPINE_TAG=alpine-poc bash docker/production/validate-alpine-poc.sh
```