# Matriz de validação — PHP Alpine POC

**Imagem:** `nexshape-production-php:alpine-poc`  
**Branch:** `security/poc-php-alpine-production`  
**Ambiente alvo dos testes funcionais:** staging / compose de teste (nunca produção Coolify com Strict em NO-GO).

Legenda: ✅ executado · ⏳ pendente · 🚫 fora do escopo desta POC

---

## A. Build e imagem

| ID | Critério | Como validar | Status |
|----|----------|--------------|--------|
| A1 | Build `linux/amd64` | `docker build -f docker/production/Dockerfile.php-alpine --target php-runtime` | ✅ Dev 2026-12-29 |
| A2 | Digests CLI ≠ FPM | Args no Dockerfile; `resolve-php-alpine-digests.sh` | ✅ |
| A3 | `validate-build-arch-alpine.sh` | Automático no build + `docker run … nexshape-validate-build-arch.sh` | ✅ |
| A4 | `php-fpm -t` | Incluído em A3 | ✅ |
| A5 | Laravel 12.78.0 no vendor | A3 (`InstalledVersions`) | ✅ |
| A6 | Sem `/usr/bin/curl` | A3 | ✅ |
| A7 | `gosu` amd64 | A3 | ✅ |
| A8 | Compare extensões vs Debian | `compare-php-extensions.sh` | ⏳ VPS (requer tag `112eb82`) |

---

## B. Segurança (scanner)

| ID | Critério | Como validar | Status |
|----|----------|--------------|--------|
| B1 | Syft SBOM | `validate-alpine-poc.sh` | ⏳ VPS |
| B2 | Grype (sem exclusões genéricas) | idem | ⏳ VPS |
| B3 | Trivy HIGH/CRITICAL | idem | ⏳ VPS |
| B4 | Comparar contagens vs `112eb82` | Relatórios em `/root/nexshape-security/alpine-poc-*` | ⏳ VPS |
| B5 | `composer audit` | `validate-alpine-poc.sh` (composer:2 + volumes-from) | ⏳ VPS |
| B6 | Scanner integrado produção | `scan-production-images.sh` inalterado | 🚫 POC não substitui as 4 imagens prod |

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

---

## D. MySQL client (container PHP)

| ID | Critério | Comando / nota | Status |
|----|----------|----------------|--------|
| D1 | `mysqldump` no PATH | `docker run … which mysqldump` | ✅ (build) |
| D2 | Dump lógico completo | Flags Spatie / native backup | ⏳ staging |
| D3 | TLS | `mysqldump --ssl-mode=REQUIRED` (se usado) | ⏳ |
| D4 | Auth plugin MySQL 8.4 | User app real em DB test | ⏳ |
| D5 | Charset UTF-8 | Restore com acentuação | ⏳ |

**Nota:** cliente `mariadb-client` no Alpine fala protocolo MySQL; não confundir com troca do **servidor** MySQL.

---

## E. MySQL servidor — FIPS (investigação paralela)

| ID | Critério | Status |
|----|----------|--------|
| E1 | 7× High Grype classificados (FIPS vs NEVR) | Documentado em `PRODUCTION_HARDENING_PHASE3.md` / `RESIDUAL_VULNERABILITY_ANALYSIS.md` |
| E2 | Evidência Oracle por ELSA | ✅ links oficiais; ELSA-2026-500448 não verificável |
| E3 | Instalar RPM `_fips` | 🚫 reprovado sem FIPS ativo |

---

## F. Comandos úteis (staging)

Substituir serviço PHP num compose **de teste** (exemplo — ajustar nomes):

```bash
export NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-poc

# Smoke
docker run --rm -e APP_KEY=base64:... -e DB_HOST=... \
  "$NEXSHAPE_PHP_IMAGE" php artisan about

# Testes (imagem não inclui dev dependencies — correr do CI ou montar código dev)
# docker compose -f docker-compose.test.yml run --rm php php artisan test
```

---

## G. Critério de saída da POC

Considerar **pronta para decisão de merge** na branch principal do Dockerfile (não pedido nesta fase) somente se:

1. B2/B3 na VPS mostrarem redução material de H/C **ou** justificativa formal aceita por negócio (fora do repo).
2. C1–C15 passam em staging.
3. D2–D5 passam com MySQL de produção **em réplica/test**, não em prod live.
4. `compare-php-extensions.sh` sem divergência na lista canônica.
5. Documentação atualizada com números finais Grype/Trivy.

Até lá: **NO-GO** produção (ver `PRODUCTION_RELEASE_DECISION.md`).