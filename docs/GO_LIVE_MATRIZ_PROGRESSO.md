# Matriz de progresso go-live — meta 90% produção

**Objetivo:** sair de **~70%** (estado pós-release branch) para **≥90%** “pronto para produção comercial” com **evidência rastreável**, não só código mergeado.

**Branch de release:** `release/v1.0.0-go-live-2026-12-24`  
**Como atualizar:** preencher colunas *Evidência* e *Status* após cada execução em homolog; ajustar `status_pct` em `scripts/homolog-status.csv` e rodar `.\scripts\homolog-score.ps1` (CSV local, não versionado).

**Peso total:** 100 pontos → **Score produção = soma dos pontos obtidos**.

---

## Score atual (estimativa 2026-12-24)

| Faixa | Pontos possíveis | Pontos obtidos | % do item |
|-------|------------------|----------------|-----------|
| Código & CI | 25 | **20** | 80% |
| Segurança baseline | 15 | **12** | 80% |
| Homologação integrações | 30 | **3** | 10% |
| Operação & dados | 20 | **6** | 30% |
| Jornadas & multi-tenant | 10 | **2** | 20% |
| **TOTAL** | **100** | ver `homolog-score.ps1` | |

**Duas leituras:**

| Métrica | Valor atual (2026-12-24) | Significado |
|---------|--------------------------|-------------|
| **Engenharia** | **~70%** | Código, testes, docs, branch release — estimativa da tabela acima |
| **Homolog (script)** | **~40–45%** | Peso forte em MP, deploy, backup, jornadas E2E ainda em 0% no CSV |

\*No CSV, itens só com código usam `status_pct` 75 até homologar (100).

### Regra de pontuação por item

| Status | % do peso do item |
|--------|-------------------|
| Não iniciado | 0% |
| Implementado, sem evidência em homolog | 30% |
| Homologado com evidência (log, print, ticket) | 100% |
| Falhou homolog | 0% até correção + re-teste |

**Meta GO:** Score **≥ 90 pontos** **e** todos os itens **P0** com status **Homologado**.

---

## Matriz P0 (bloqueadores)

| ID | Entrega | Peso | Dono sugerido | % atual | Critério de aceite (100%) | Evidência (preencher) | Status |
|----|---------|------|---------------|---------|---------------------------|------------------------|--------|
| P0-01 | Deploy homolog + migrations | 8 | DevOps / Backend | 30% | Branch release em servidor homolog; `php artisan migrate:status` sem pendentes; app responde `/up` e `/api/v1/health` | | Pendente |
| P0-02 | `app:deploy:checklist --target=homologacao` | 5 | Backend | 0% | Comando exit 0; APP_KEY, BD, migrations, `deploy_releases` OK | | Pendente |
| P0-03 | `php artisan test` em homolog/CI | 4 | Backend | 80% | 113+ testes verdes no pipeline ou no servidor pós-deploy | Local: PASS 2026-12-24 | Parcial |
| P0-04 | `composer audit` CI | 3 | Backend | 50% | Job Backend CI verde com step audit | Workflow adicionado; aguardar run remoto | Parcial |
| P0-05 | Smoke API | 5 | QA / Backend | 0% | `app:api:smoke --url={HOMOLOG}` OK com credenciais teste | | Pendente |
| P0-06 | Mercado Pago sandbox | 8 | Backend / Financeiro | 0% | Pagamento sandbox aprovado; webhook HMAC recebido; registro em `payment_webhook_logs` | | Pendente |
| P0-07 | Loja `/loja` checkout | 6 | QA / Backend | 30% | Pedido teste criado; estoque coerente; e-mail confirmação ou log de fila | Testes PHPUnit apenas | Parcial |
| P0-08 | Finance Hub pull real | 6 | Backend + Paiva Finance | 30% | `GET /api/v1/finance/payments` com token homolog; cursor/paginação; amostra conferida com Hub | Testes mock | Parcial |
| P0-09 | SSO Portal Central E2E | 5 | Backend + HUB | 30% | Login via JWT homolog; sessão web criada; `sso-smoke.php` OK contra URL homolog | Testes PHPUnit | Parcial |
| P0-10 | Registro `/admin/deploy` | 4 | Release manager | 0% | Homolog v1.0.0 marcada **aprovada** para liberar checklist prod | | Pendente |
| P0-11 | Isolamento 2 empresas | 6 | QA / Segurança | 0% | Usuário empresa A não vê dados empresa B (web + API amostra); admin sem impersonação bloqueado na API prof. | Código + testes unit. | Parcial |
| P0-12 | Backup + restore teste | 6 | DevOps | 0% | `backup:run` + restore em BD isolada documentado (RTO/RPO) | | Pendente |
| P0-13 | Filas + scheduler | 6 | DevOps | 30% | `queue:work` ativo; cron `schedule:run`; job de e-mail processado | Desenho em `console.php` | Parcial |
| P0-14 | Jornada aluno Android | 4 | QA Mobile | 30% | `TESTE_ALUNO_CHECKLIST.md` executado em homolog com APK release/debug apontando homolog | | Pendente |
| P0-15 | Jornada profissional API | 4 | QA | 0% | Listar pacientes, aprovar request, plano treino — sem 403 indevido | | Pendente |

**Soma pesos P0:** 90 pontos (restante 10 pontos = P1 abaixo para chegar a 100).

---

## Matriz P1 (para consolidar >90% e folga)

| ID | Entrega | Peso | Dono | % atual | Critério de aceite | Evidência | Status |
|----|---------|------|------|---------|-------------------|-----------|--------|
| P1-01 | `npm run build` + assets homolog | 2 | Frontend | 30% | `public/build` servido; login sem 404 JS/CSS | | Pendente |
| P1-02 | Android `assembleRelease` | 2 | Mobile | 0% | AAB/APK assinado; `API_BASE_URL` produção/homolog correto | | Pendente |
| P1-03 | PHPStan sem regressão crítica | 2 | Backend | 0% | `composer phpstan` OK ou baseline acordado | | Pendente |
| P1-04 | Impersonation web (sem IDOR) | 2 | Segurança | 30% | Teste manual admin → clínica → paciente só do tenant | | Pendente |
| P1-05 | Créditos IA checkout | 2 | QA | 0% | Compra pacote créditos + saldo atualizado | | Pendente |

---

## Mapa % atual → % meta (por dimensão)

```text
                    Atual    Meta 90%    Gap
Código & CI          80%      95%       homolog + build + PHPStan
Segurança            80%      90%       pentest leve / impersonation manual
Integrações          10%      95%       MP + Hub + SSO em homolog
Operação             30%      90%       backup restore + filas
Jornadas / tenant    20%      90%       checklists QA executados
────────────────────────────────────────────
Produção (global)   ~70%     ≥90%       ~20 pts na matriz P0/P1
```

---

## Roteiro semanal sugerido (homologação)

### Dia 1 — Infra e gate automático
1. Deploy branch `release/v1.0.0-go-live-2026-12-24` em homolog.  
2. `.env` homolog (sem secrets de prod).  
3. `migrate --force`, `config:cache`, `npm run build`.  
4. P0-01, P0-02, P0-03, P0-05.

### Dia 2 — Dinheiro e integrações
1. P0-06 MP sandbox (+ reembolso se aplicável).  
2. P0-07 loja.  
3. P0-08 Finance Hub com time Paiva.  
4. P0-09 SSO.

### Dia 3 — Tenant, ops, mobile
1. P0-11 duas empresas.  
2. P0-12 backup/restore.  
3. P0-13 filas/scheduler.  
4. P0-14, P0-15 checklists.

### Dia 4 — Fechamento
1. P0-10 registro deploy aprovado.  
2. P1 itens remanescentes.  
3. Atualizar esta matriz → recalcular score.  
4. Se **≥90** e P0 homologados: parecer **GO condicional** para cutover (ainda sem prod sem autorização).

---

## Registro de evidências (copiar por execução)

```markdown
### Evidência — {ID} — {data}
- **Ambiente:** homolog | URL:
- **Executor:**
- **Comando / passos:**
- **Resultado:** OK | FALHA
- **Anexo:** (link ticket, screenshot, trecho de log sem PII)
- **Score item:** __/peso
```

---

## Comandos rápidos

```bash
cd backend
php artisan test
php artisan app:deploy:checklist --target=homologacao
php artisan app:api:smoke --url=https://SEU-HOMOLOG --email=... --password=...
php scripts/sso-smoke.php
php artisan commissions:release-available --dry-run
```

---

## Links

- [GO_LIVE_PARECER_2026-12-24.md](./GO_LIVE_PARECER_2026-12-24.md)
- [GO_LIVE_CHECKLIST (fases A–D)](../backend/docs/GO_LIVE_CHECKLIST.md)
- [API_REFERENCE_GO_LIVE.md](./API_REFERENCE_GO_LIVE.md)
- [TESTE_ALUNO_CHECKLIST.md](./TESTE_ALUNO_CHECKLIST.md)