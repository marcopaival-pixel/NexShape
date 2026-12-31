# Decisão de liberação para produção (Coolify Strict)

**Referência produção (Debian):** commit `112eb82914893b7efb8b3957878a3c288cd8a35c`  
**POC Alpine (experimental):** branch `security/poc-php-alpine-production` — ver [PHP_ALPINE_POC.md](./PHP_ALPINE_POC.md)  
**Commit referência SQLite/staging:** `19910db87b1376ec292f54e7ecbc7e64e3904199`  
**Data da decisão:** 2026-12-29 (causa raiz SQLite Alpine; staging 1 priorizado)  
**Política:** Coolify **Strict** (Grype/Trivy — High e Critical bloqueiam deploy).  
**Evidências detalhadas:** [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) · Homologação: [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md)

---

## Veredito

### **NO-GO** para deploy em produção sob política Strict **inalterada**

**Motivo principal:** a imagem **PHP-FPM** permanece reprovada pelos scanners (Grype: 17 Critical / 133 High; Trivy: 1 Critical / 76 High na auditoria VPS). A maioria dos bloqueadores são pacotes Debian 13 **sem correção publicada** no tracker (ex.: CVE-2026-6653 em `libxml2`, múltiplos CVE em `libcurl4t64` marcados won't fix ou sem DSA trixie). **Não** há base alternativa homologada que elimine esses achados sem re-arquitetar backups MySQL ou abandonar extensões obrigatórias.

### Componentes com evidência favorável

| Componente | Scanner VPS | Deploy Strict isolado |
|------------|-------------|------------------------|
| Nginx `nexshape-production-web` | Sem H/C reportados | **Compatível** com GO técnico |
| Redis `nexshape-production-redis` | 2 Low (Grype) | **Compatível** |
| MySQL `nexshape-production-mysql` | Trivy **0** H/C; Grype **7** H (majoria FIPS/mismatch) | **Condicional** — ver §2 e matriz em SECURITY_FINAL_BLOCKERS §3 |
| PHP Alpine `alpine-poc` (POC) | Grype **2** H (`sqlite-libs`); Trivy **0** H/C; build VPS OK | **Não produção** — homologação C1–C15 em **staging 1**; CVE **upstream** (§4.2) |

**Imagens homologadas staging 1 (`fc9d812` / `c197221`, 2026-12-31):** Grype reporta **8× High** em `nexshape-production-php:alpine-fc9d812`, **5× High** em `nexshape-production-web:fc9d812` e **7× High** em `nexshape-production-mysql:c197221` (detalhe e mitigações em [PR39_FC9D812_VULNERABILITY_RECONCILIATION.md](./PR39_FC9D812_VULNERABILITY_RECONCILIATION.md)). Esses achados **bloqueiam** Coolify Strict em produção; **não** bloqueiam, por política documentada, a homologação HTTPS isolada com BasicAuth e rede internal.

O Compose de produção **não** permite deploy parcial pelo Coolify; portanto **NO-GO global** até PHP passar ou existir **decisão formal de risco aceito** (fora do escopo deste documento técnico — requer aprovação de negócio e registro de exceção **por CVE**, não lista genérica).

---

## 2. MySQL — condição

- Achados Grype High ligados a **variantes FIPS** (ELSA-2026-50075, 500743, 50346): **não** corrigir instalando RPMs `_fips` sem FIPS ativo e sem evidência Oracle de NEVR aplicável ao pacote `1:3.5.10-1.0.1.el9_9`.
- ELSA-2026-500448: **não verificável** em linux.oracle.com — tratar como dado até export Coolify.
- **Ação:** reexecutar `scan-production-images.sh` após merge do patch do scanner; classificar cada um dos 7 High com `rpm -q` + errata.

Se após análise **todos** os 7 forem FIPS-only / mismatch NEVR: MySQL deixa de ser bloqueador; **PHP continua bloqueando o stack**.

---

## 3. Alterações propostas nesta branch (sem deploy)

| Alteração | Impacto na decisão |
|-----------|-------------------|
| `scan-production-images.sh` — bugs de relatório e cache Trivy | **Melhora operação**; não remove CVE PHP |
| Documentação residual | **Suporte à decisão NO-GO** e backlog |
| **Sem** mudança em Dockerfile PHP/MySQL/Nginx/Redis | Superfície de ataque inalterada |

---

## 4. Caminhos para futuro GO (ordenados)

1. **Rebuild periódico** quando Debian publicar DSA para `libxml2`, `curl`, etc. (`apt-get upgrade` já no Dockerfile).
2. **Backlog produto:** mover `mysqldump` para sidecar ou `docker exec` no serviço MySQL → remove Perl/Kerberos do PHP (reduz matches, não elimina libcurl/libxml2).
3. **Exceção de risco documentada** por CVE (aprovada fora do repo) — **proibido** exceção genérica no scanner.
4. **POC Alpine** — `Dockerfile.php-alpine` + tag `nexshape-production-php:alpine-poc` (não deployada). Build amd64 e scanners VPS **registrados**; matriz C1–C15 via [STAGING_HOMOLOGATION_PLAN.md](./STAGING_HOMOLOGATION_PLAN.md) + [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md). Comparativo: [PHP_DEBIAN_VS_ALPINE.md](./PHP_DEBIAN_VS_ALPINE.md).
5. **Staging isolado** — `docker/compose.staging.yaml` (sem alterar Compose prod).

---

## 4.1. POC Alpine — impacto na decisão (2026-12-29)

| Item | Efeito no NO-GO global |
|------|----------------------|
| Novo Dockerfile experimental | **Nenhum** — produção continua Debian `docker/production/Dockerfile` |
| Scanner / Compose prod | **Inalterados** |
| Scans VPS Alpine | **Registrados** — 2 High sqlite; scanner integrado `vulnerability_policy_failures=2` (PHP POC + MySQL) |
| Evidência funcional | **Incompleta** até C1–C15 em staging 1 com evidências arquivadas |
| Mitigação `sqlite-libs` via `NEXSHAPE_ALPINE_SQLITE=0` | **Invalidada** — PHP oficial permanece ligado a `libsqlite3.so.0` ([SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) §2) |
| Correção CVE-2026-154739/740 | **Bloqueador upstream** Alpine até pacote corrigido verificável |

**Veredito POC:** continua **NO-GO** para produção; **GO preparação** homologação staging 1 com imagem `alpine-poc` já validada na VPS.

### 4.2. SQLite Alpine — decisão técnica

- **NO-GO** permanece enquanto Grype reportar High em `sqlite-libs` **e** política Strict não tiver exceção assinada por CVE.
- **Não** planejar zerar High removendo pacotes APK ou variante `nosqlite`.
- **Prioridade operacional:** executar matriz C1–C15; manter pendência MySQL **ELSA-2026-120656** e **ELSA-2026-121299** conforme [SECURITY_FINAL_BLOCKERS.md](./SECURITY_FINAL_BLOCKERS.md) §3.

---

## 5. Checklist antes de rever decisão

- [ ] `NEXSHAPE_IMAGE_TAG=<tag> bash docker/production/scan-production-images.sh` → exit **0** nas quatro imagens
- [ ] `summary.txt` com `vulnerability_policy_failures=0`
- [ ] Coolify deploy de teste — scanner **conclui** (sem “scan could not run”)
- [ ] Smoke HTTP/HTTPS + MySQL + Redis
- [ ] `composer audit` limpo ou com aceite registrado (app layer)
- [ ] (Opcional Alpine) `validate-alpine-poc.sh` + matriz [PHP_ALPINE_VALIDATION.md](./PHP_ALPINE_VALIDATION.md) — só relevante se migrar base PHP

---

## 6. Aprovações

| Papel | GO / NO-GO | Data | Notas |
|-------|------------|------|-------|
| Engenharia (esta análise) | **NO-GO** | 2026-12-29 | Scanner PHP + distro |
| Produto / negócio | _pendente_ | | Exceção de risco se aplicável |
| Operações (VPS) | _pendente_ | | Re-scan pós-merge |

**Commit, push e merge:** aguardando revisão humana do relatório final (pedido explícito do plano de remediação).