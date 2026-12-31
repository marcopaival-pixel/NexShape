# PR #38 — Auditoria final, correções preventivas e preparação go-live

**Escopo:** inventário ponta a ponta, segurança de imagens, política de scanner Coolify, preparação HTTPS homologação e gates de produção.  
**Baseline VPS validada:** commit `4c95cf7`, imagens `alpine-fc9d812` / `fc9d812` / `c197221`, estabilidade 60 min **PASS** (3668 s, 57/57 amostras).  
**Evidência estabilidade (preservar, não repetir sem mudança de runtime):**  
`/root/nexshape-security/stability-60min-4c95cf7-20261231_133030/scheduler-stability-20261231T133030Z`

**Data da auditoria (repositório):** 2026-12-31  
**Erratum (PR #39):** contagens Grype/Trivy da tag `fc9d812` foram **substituídas** por [PR39_FC9D812_VULNERABILITY_RECONCILIATION.md](./PR39_FC9D812_VULNERABILITY_RECONCILIATION.md) (VPS `scans-pr30`). Este ficheiro mantém-se como inventário de gates; não usar §3.1–3.2 para números de CVE.

---

## 1. Inventário de arquitetura

| Camada | Localização | Runtime homolog (`nexshape-staging-1`) | Produção Coolify |
|--------|-------------|----------------------------------------|------------------|
| Backend | `backend/` Laravel 12, PHP 8.3 | FPM imagem `nexshape-production-php:alpine-fc9d812` | Debian trixie ou migração Alpine pós C1–C15 |
| Frontend web | Vite + Blade em `backend/resources` | Nginx `nexshape-production-web:fc9d812` | idem |
| Mobile | `android/` (Kotlin, Sanctum) | API via túnel SSH (recomendado) ou HTTPS pós ingress | `nexshape.paivatech.com.br` |
| DB | MySQL 8.4 LTS | `nexshape_staging`, volume dedicado | volume prod isolado |
| Cache/filas | Redis 7 + phpredis | instância/senha staging | `nexshape-production-redis` |
| Workers | `queue`, `scheduler`, `reverb` | limits + estabilidade validada | compose produção |
| Proxy | Traefik Coolify 3.8 | **Rota HTTPS ainda não instalada** | prod |
| CI | `.github/workflows/backend-ci.yml`, `docker-production.yml` | `test-staging-ops.sh` + PHPUnit MySQL | build/scanner GHCR |
| Ops staging | `docker/staging/*.sh`, overlays Compose | 3 overlays obrigatórios + ingress opcional | N/A |
| Segurança | `docker/production/scan-production-images.sh`, `docs/security/*` | scan homolog opcional | Strict Coolify |

**Dev local:** `docker/compose.yaml` (Sail, PHP 8.5) — **não** é paridade de produção; homologação oficial é staging 1 na VPS.

---

## 2. Fase 01 — Auditoria preventiva global (achados)

Legenda severidade: **P0** bloqueia go-live; **P1** bloqueia homologação HTTPS ou risco alto; **P2** correção preventiva / débito curto; **P3** informativo ou aceite documentado.

| ID | Severidade | Área | Achado | Status | Bloqueia homolog HTTPS | Bloqueia prod Strict |
|----|------------|------|--------|--------|------------------------|----------------------|
| PR38-001 | P2 | UI web | `login.blade.php` / `home.blade.php` ligavam Paiva Tech sempre a `localhost:3000` (homolog/prod quebrado) | **Corrigido** neste PR (paridade `layouts/app.blade.php`) | Não | Não |
| PR38-002 | P1 | Ingress | DNS homolog aponta VPS; `compose.staging.ingress.yaml` + `staging-ingress.sh` **não** aplicados — sem rota pública | Pendente VPS | **Sim** | Não |
| PR38-003 | P1 | Env staging | `docker/env.staging.example`: `SANCTUM_STATEFUL_DOMAINS` default só `127.0.0.1,localhost` — ao activar HTTPS falta checklist secção comentada | Documentado; aplicar na VPS | **Sim** (C3/C10) | Não |
| PR38-004 | P0 | Scanner prod | PHP Alpine staging: **2× High** `sqlite-libs` (Grype); PHP Debian prod: centenas H/C | Upstream Alpine/SQLite | Não (staging isolado) | **Sim** |
| PR38-005 | P1 | Scanner prod | MySQL: 7× High Grype; maioria FIPS/mismatch + 1–2 RPM atualizáveis | Rebuild + classificação | Não | **Sim** (Strict) |
| PR38-006 | P2 | Público | `backend/public/debug-bootstrap.php` — só `127.0.0.1` no PHP; confirmar que Nginx **não** expõe em homolog/prod | Verificar config Nginx | Se exposto | Se exposto |
| PR38-007 | P3 | Funcional | `AIPrescriptionController` `is_mock`; `AiRetentionService` aproximação; `AgendaService` TODO notificações | Parcial/simulado | Não | Não |
| PR38-008 | P3 | CI dev | `test-staging-ops.sh` compose-merge no WSL+Docker Desktop pode falhar path `C:\mnt\c\...` | Ambiente; CI Linux OK | Não | Não |
| PR37-001…010 | — | Estabilidade | Contrato coleta, OOM ROTATED, modalidades — ver [STAGING_AUDITORIA_PREVENTIVA.md](./STAGING_AUDITORIA_PREVENTIVA.md) | Corrigido #37 | Não | Não |

**Rollback / deploy:** [STAGING_RELEASE_SEQUENCE.md](./STAGING_RELEASE_SEQUENCE.md), [staging-rollback-homolog-https.sh](../../docker/staging/staging-rollback-homolog-https.sh).  
**Isolamento tenant:** validar em C2 (homolog); código usa scopes Laravel — sem alteração neste PR.

---

## 3. Fase 02 — Segurança das imagens Docker

Fontes: export Coolify 2026-12-29, VPS, [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md), [VULNERABILITY_MATRIX.md](./VULNERABILITY_MATRIX.md), [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md) §B.1, [REDIS_REMEDIATION.md](./REDIS_REMEDIATION.md).

**Política:** ausência num motor **não** prova falso positivo; comparar NEVR/`apk info` com errata; **sem** allowlist automática, **sem** FIPS indiscriminado, **sem** remover `sqlite-libs` do PHP upstream.

### 3.1 PHP runtime (Alpine homolog `alpine-fc9d812`)

| ID briefing | ID canónico | Pacote | Instalado | Fix disponível | Aplicável amd64 | Exploração | Mitigação | Risco residual | Homolog | Prod Strict |
|-------------|-------------|--------|-----------|----------------|-----------------|------------|-----------|----------------|---------|-------------|
| CVE-2026-154739 | CVE-2026-154739 | sqlite-libs | 3.54.1-r1 | Aguardar Alpine >3.55.0 patched | Sim | FTS5; baixa com MySQL-only | `DB_CONNECTION=mysql`; não importar `.sqlite` não confiável | High Grype até upstream | Aceite isolado | **Bloqueia** |
| CVE-2026-154740 | CVE-2026-154740 | sqlite-libs | idem | idem | Sim | idem | idem | idem | Aceite isolado | **Bloqueia** |

BusyBox/OpenSSL na **mesma** imagem PHP Alpine: revalidar em `/root/nexshape-security/<tag>/grype.json` pós-build; Trivy VPS reportou **0** H/C na POC homologada.

### 3.2 Web (Nginx `nexshape-production-web:fc9d812`)

| ID briefing | Pacote típico | Notas | Homolog | Prod |
|-------------|---------------|-------|---------|------|
| CVE-2026-157324 | busybox* | Briefing operador; mapear para versão `apk` em SBOM actual | Scan tag | Scan tag |
| CVE-2026-120664 | openssl/libssl | Alpine 3.24 + `apk upgrade` em Dockerfile — [PHP_WEB_REMEDIATION.md](./PHP_WEB_REMEDIATION.md) | VPS: 0 H/C histórico | Revalidar Strict |

**Status VPS (ref.):** Nginx custom **0 High/Critical** Grype/Trivy no export 2026-12-29.

### 3.3 MySQL (`nexshape-production-mysql:c197221`)

| ID | Pacote | NEVR / notas | Classificação | Homolog | Prod |
|----|--------|--------------|---------------|---------|------|
| ELSA-2026-50075 | openssl | Grype `fixed_in` FIPS epoch 10 ≠ non-FIPS instalado | **N/A** (variante FIPS) | N/A | Documentar |
| ELSA-2026-50346 | gnutls | Canal non-FIPS ≥ backport FIPS antigo | **N/A** / já superior | N/A | Documentar |
| ELSA-2026-500448 | openssl | Errata Oracle não localizada | **Inconclusiva** | N/A | Aguardar fonte |
| ELSA-2026-500743 | openssl-libs | Variante `_fips` | **N/A** | N/A | Documentar |
| ELSA-2026-120656 | sqlite-libs | Fix `3.34.1-13.el9_9` | **Aplicável** — rebuild | Próximo build | Condicional |
| shadow-utils | shadow-utils | `el9_9.1` | **Corrigível** rebuild | Próximo build | Condicional |

Trivy VPS: **0** High/Critical MySQL; Grype **7** High — distinção operacional vs política em `summary.txt`.

### 3.4 Redis (`nexshape-production-redis:c197221`)

| ID briefing | Pacote | Tratamento | Status |
|-------------|--------|------------|--------|
| CVE-2025-46686 | (Redis/Alpine — validar SBOM) | `apk upgrade` em [redis/Dockerfile](../../docker/production/redis/Dockerfile) | **Corrigido** build endurecido |
| CVE-2025-49112 | idem | idem | **Corrigido** |

VPS pós-remediação: Grype **2 Low**; Trivy **0** H/C — **GO** sob limiar Strict.

### 3.5 Go / gosu (MySQL e outros)

GO-2026-* / CVE em `stdlib` antigo: **corrigido** rebuild gosu go1.26.12 ([VULNERABILITY_MATRIX.md](./VULNERABILITY_MATRIX.md)).

### 3.6 Estratégia se novas imagens forem necessárias

1. Build isolado na VPS ou CI com tag nova + `scan-production-images.sh`.  
2. `validate-alpine-poc.sh` ou homolog validate para PHP; smoke `staging-ops.sh validate`.  
3. **Não** substituir stack activa sem rollback tag documentada em `validate-compose-config.py`.  
4. Preservar evidência 60 min — repetir estabilidade só se mudar queue/scheduler/php-fpm entrypoint/resources.

---

## 4. Fase 03 — Scanner Coolify e política de segurança

| Cenário | Sintoma | Distinção | Acção |
|---------|---------|-----------|-------|
| Falha operacional | `Deploy blocked: The scan could not run` | Sem lista CVE | [COOLIFY_SCAN_TROUBLESHOOTING.md](./COOLIFY_SCAN_TROUBLESHOOTING.md) checklist VPS |
| Reprovação política | Deploy blocked + achados | `vulnerability_policy_failures > 0`, exit **2** script | Remediação por imagem (§3) |
| Scanner OK | Relatório JSON gerado | `operational_failure_events=0` | Prosseguir health/smoke |

**Correcções no repo (reprodução manual):** `scan-production-images.sh` — contadores, cache Trivy, `grype_json_to_table` sem crash; testes `docker/production/test-phase3-scripts.sh` (**executado WSL 2026-12-31: PASS**).

**Pendente:** deploy de teste Coolify com log completo para fechar «scan could not run» — **não** declarado resolvido sem evidência painel.

**Compatibilidade:** Syft/Grype/Trivy pinados no script; AMD64 explícito; memória/timeout — ver limites VPS (2 vCPU, 8 GiB + swap).

---

## 5. Homologação HTTPS (pré-requisito explícito do objetivo)

| Passo | Artefacto | Estado |
|-------|-----------|--------|
| Stack healthy 7 serviços | VPS `4c95cf7` | **OK** (estabilidade) |
| Ajustar `.env.staging` HTTPS | [STAGING_HTTPS_TRAEFIK.md](./STAGING_HTTPS_TRAEFIK.md) §4 | Pendente |
| Rede ingress + Traefik | `staging-ingress.sh` | Pendente |
| `install` rota dynamic | `homolog-nexshape.paivatech.com.br` | **Pendente** |
| C1–C15 + evidências | [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md) | Pendente |
| Build web Reverb host | `build-staging-homolog-images.sh` se mudar `VITE_*` | Condicional |

**API mobile (C3):** preferir túnel SSH; não remover BasicAuth na borda para Bearer embutido no APK.

---

## 6. Testes executados nesta auditoria (não substituem VPS)

| Teste | Ambiente | Resultado |
|-------|----------|-----------|
| `docker/staging/test-staging-ops.sh` | WSL | OK (SKIP esperados: env 777, resource-limits fixture) |
| `test-scheduler-stability-sample-contract.sh` | WSL | OK |
| `test-scheduler-stability-accelerated-modalities.sh` | WSL | OK |
| `docker/production/test-phase3-scripts.sh` | WSL | OK |
| Estabilidade 60 min | VPS `4c95cf7` | **PASS** (baseline — não repetir por docs/admin) |

---

## 7. Decisão consolidada GO / NO-GO

| Gate | Veredito | Condição para GO |
|------|----------|------------------|
| Runtime staging (scheduler/queue/OOM) | **GO** | Evidência 60 min preservada |
| Homolog HTTPS público | **NO-GO** | Executar §5 + C1–C15 |
| Scanner manual 4 imagens homolog (`fc9d812` / `c197221`) | **NO-GO** política Strict | Grype **20× High** somados — PHP **8**, Web **5**, MySQL **7** (Redis 2× Low); ver [PR39_FC9D812_VULNERABILITY_RECONCILIATION.md](./PR39_FC9D812_VULNERABILITY_RECONCILIATION.md) §2 |
| Coolify deploy Strict produção | **NO-GO** | [PRODUCTION_RELEASE_DECISION.md](./PRODUCTION_RELEASE_DECISION.md) |
| Nginx + Redis | **GO técnico** | Histórico 0 H/C |
| Acesso computadores autorizados | **CONDICIONAL** | HTTPS + auth Traefik + SANCTUM/SESSION alinhados |

---

## 8. Comandos VPS (pós-merge PR #37 + #38)

```bash
cd /caminho/NexShape && git fetch && git checkout main && git pull   # até commits mergeados
unset NEXSHAPE_STAGING_PROJECT COMPOSE_PROFILES

bash docker/staging/staging-ops.sh validate-config
bash docker/staging/staging-ops.sh status

# Scanner (não confundir exit 1 operacional vs 2 política)
NEXSHAPE_IMAGE_TAG=fc9d812 bash docker/production/scan-production-images.sh
grep -E 'operational_|vulnerability_policy' /root/nexshape-security/fc9d812/summary.txt

# HTTPS (quando aprovado) — ver STAGING_HTTPS_TRAEFIK.md
# export NEXSHAPE_STAGING_INGRESS=1
# bash docker/staging/staging-ingress.sh install
```

---

## 9. Referências cruzadas

- Estabilidade PR #37: [STAGING_AUDITORIA_PREVENTIVA.md](./STAGING_AUDITORIA_PREVENTIVA.md), [PR32_SCHEDULER_STABILITY.md](./PR32_SCHEDULER_STABILITY.md)  
- Bloqueios finais: [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md)  
- Plano homolog: [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md)  
- Recursos Docker: [DOCKER_RESOURCE_LIMITS.md](../DOCKER_RESOURCE_LIMITS.md)

*Documento vivo do PR #38. Alterações exclusivamente administrativas/documentação não invalidam a evidência de estabilidade de `4c95cf7`.*