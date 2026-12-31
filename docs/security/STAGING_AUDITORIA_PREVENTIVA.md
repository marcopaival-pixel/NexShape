# Auditoria preventiva — homologação staging (PR #37)

Escopo: scripts em `docker/staging/`, overlays Compose staging, Traefik documentado, workflows CI que executam `test-staging-ops.sh`, `docs/security/*` de homologação. Sem alteração de código da aplicação, produção, ou stack activa na VPS.

## Resumo executivo

| Área | Estado |
|------|--------|
| Contrato coleta / pré-voo | Corrigido + testes obrigatórios em `test-staging-ops.sh` |
| Modalidades 5 / 30 / 60 min (veredito) | Simulação determinística em `test-scheduler-stability-accelerated-modalities.sh` |
| Integração Docker descartável (5 min) | `test-scheduler-stability-preflight-docker.sh` (SKIP se imagens ausentes no runner) |
| VPS stack `nexshape-staging-1` | Pendente: pré-voo real pós-`git pull` (não executado neste PR) |
| HTTPS / Traefik | Auditado em documentação; não activado nesta etapa |

---

## Registo de itens

### PR37-001 — Parsing pré-voo linha única

| Campo | Valor |
|-------|-------|
| **Arquivo** | `docker/staging/scheduler-stability-lib.sh` (antigas L708–734) |
| **Problema** | `stability_collect_sample_fields` emitia todos os campos numa linha; `stability_run_preflight` usava `while read` por linha → só `mem` era interpretado; `cpu=0.11` falhava como “não inteiro”. |
| **Causa raiz** | Contrato de saída ≠ contrato de consumo. |
| **Severidade** | Bloqueador homologação |
| **Impacto** | Pré-voo FALHA com stack saudável (VPS PR #36). |
| **Correção** | Saída **um registo `campo=valor` por linha**; parser `stability_sample_parse_records` (primeiro `=`); validação `stability_validate_collected_sample`; log humano via `stability_sample_fields_display_line`. |
| **Teste** | `test-scheduler-stability-sample-contract.sh` + fixture `fixtures/stability-sample-vps-pr37.records` |
| **Evidência** | WSL: `bash docker/staging/test-scheduler-stability-sample-contract.sh` → OK |
| **Status** | Corrigido |
| **Validação** | Unitário / simulação |

### PR37-002 — `host_mem` composto na validação

| Campo | Valor |
|-------|-------|
| **Arquivo** | `scheduler-stability-lib.sh` — `stability_validate_host_mem_value` |
| **Problema** | Pré-voo não validava `avail_kib` / `swap_free_kib` individualmente. |
| **Severidade** | Média |
| **Correção** | Regex `avail_kib=<int> swap_free_kib=<int>`; rejeição de NA/ERR/formato inválido. |
| **Teste** | Casos em `test-scheduler-stability-sample-contract.sh` |
| **Status** | Corrigido |
| **Validação** | Unitário |

### PR37-003 — Sentinelas NA / ERR / AMBIG / STALE

| Campo | Valor |
|-------|-------|
| **Problema** | Risco de normalização silenciosa para zero (não ocorria no parser antigo, mas não havia cobertura). |
| **Correção** | Falha explícita por campo; mensagem `coleta obrigatória FALHA: <campo>=<valor>` |
| **Teste** | NA, ERR, STALE, AMBIG na suite de contrato |
| **Status** | Corrigido |
| **Validação** | Unitário |

### PR37-004 — OOM kernel e rotação dmesg

| Campo | Valor |
|-------|-------|
| **Arquivo** | `stability_oom_delta`, `stability_finalize_verdict` |
| **Problema** | Contagem OOM pode **diminuir** entre execuções (buffer do kernel); delta negativo mascara evidência. |
| **Causa raiz** | `dmesg` não é log append-only persistente. |
| **Severidade** | Média |
| **Correção** | Se `now < baseline` → sentinel `ROTATED`; veredito **INCONCLUSIVE** com mensagem explícita; comparação numérica só para `^[0-9]+$`. |
| **Teste** | Bloco OOM em `test-scheduler-stability-sample-contract.sh` |
| **Status** | Corrigido |
| **Validação** | Simulação |
| **Pendência VPS** | Comparar `dmesg \| grep -ci oom` em duas datas e arquivar evidência em `report.txt` |

### PR37-005 — Formato legado (linha única PR #36)

| Campo | Valor |
|-------|-------|
| **Problema** | Here-string Bash acrescenta `\n` final — detecção ingénua por newline falhava. |
| **Correção** | Rejeitar linha única com **mais de um** token `campo=valor` separado por espaços (`return 2`). |
| **Teste** | String exacta do incidente VPS no contract test |
| **Status** | Corrigido |

### PR37-006 — Pulse com driver `storage`

| Campo | Valor |
|-------|-------|
| **Problema** | Pré-voo não aplicava critério de `pulse_work` / `pulse_containers` na amostra. |
| **Correção** | `stability_validate_collected_sample` com `pulse_driver`; alinhado a `stability_finalize_verdict`. |
| **Teste** | Contract test `pulse_storage` |
| **Status** | Corrigido |

### PR37-007 — Modalidades aceleradas (30 / 60 min)

| Campo | Valor |
|-------|-------|
| **Arquivo** | `test-scheduler-stability-accelerated-modalities.sh` |
| **Problema** | Sem prova determinística de veredito por duração sem esperar 30–60 min. |
| **Correção** | `stability_validate_args` + `stability_min_useful_samples` + `stability_finalize_verdict`; reciclagem queue via `analyze_stability`. |
| **Status** | Corrigido |
| **Validação** | Simulação (não substitui run real na VPS) |

### PR37-008 — CI ignora testes opcionais Docker

| Campo | Valor |
|-------|-------|
| **Arquivo** | `test-scheduler-stability-preflight-docker.sh`, `test-scheduler-stability-docker.sh` |
| **Problema** | `SKIP` quando imagens NexShape ausentes — aceitável no GitHub Actions, mas homologação completa exige run com imagens. |
| **Severidade** | Informativo |
| **Status** | Documentado |
| **Validação VPS** | Executar preflight-docker com tags do `env.staging.example` |

### PR37-009 — HTTPS / Traefik (etapa posterior)

| Campo | Valor |
|-------|-------|
| **Referência** | `docs/security/STAGING_HTTPS_TRAEFIK.md`, `staging-rollback-homolog-https.sh` |
| **Achado** | Fluxo rollback e BasicAuth documentados; dependem de certificados e proxies de confiança **após** estabilidade 60 min. |
| **Bloqueador** | Não para PR #37 |
| **Status** | Pendente etapa ingress |

### PR37-010 — Fluxo monitoramento (ponta a ponta)

| Etapa | Ficheiro entrada | Teste |
|-------|------------------|-------|
| Init guards | `staging-guards.sh` | `test-staging-ops.sh` |
| Pré-voo | `test-scheduler-stability.sh --preflight-only` | Contract + preflight-docker |
| Coleta periódica | `collect_sample` em `test-scheduler-stability.sh` | Já usa colectores directos (não linha única) |
| Eventos | `stability_events.py` | `test-stability-events-selftest.py` |
| Veredito | `stability_finalize_verdict` | selftest + acelerado |
| Proc UID | `stability-count-artisan.sh` | proc-uid-docker + fixtures |

**Nota:** `collect_sample` no run prolongado não passava pelo parser linha-única; o bug afectava sobretudo o **pré-voo** e diagnóstico `amostra coleta:`.

---

## Matriz de validação

| Item | Unitário | Simulação | Docker real | VPS |
|------|----------|-----------|-------------|-----|
| Contrato amostra PR #37 | Sim | — | Indirecto (preflight-docker) | Pendente |
| Pré-voo 7 serviços | Mock parcial (negative) | — | preflight-docker | Pendente |
| Run 5 min | — | Veredito samples | preflight-docker | Pendente |
| Run 30 / 60 min | — | Modalidades aceleradas | Não | Obrigatório homologação |
| OOM rotação | Sim (ROTATED) | — | — | Observação manual |

---

## Comandos consolidados (VPS — pós-merge)

Executar na raiz do repositório, **sem** reiniciar stacks nem migrations:

```bash
cd /caminho/NexShape
git fetch origin
git checkout <branch-ou-tag-PR37>
git pull

# Shell limpo (PR #31)
unset NEXSHAPE_STAGING_PROJECT COMPOSE_PROFILES

# Actualizar só scripts (sem rebuild de imagens da app)
bash docker/staging/staging-ops.sh validate-config
bash docker/staging/staging-ops.sh status

# Pré-voo real na stack existente (7 containers healthy)
export NEXSHAPE_STABILITY_EVIDENCE=/var/tmp/nexshape-stability
bash docker/staging/test-scheduler-stability.sh --preflight-only

# Smoke 5 min (opcional antes do 60 min)
bash docker/staging/test-scheduler-stability.sh 5 60

# Homologação completa (quando aprovado)
# bash docker/staging/test-scheduler-stability.sh 60 60
```

Regressão local/CI (equipa):

```bash
bash docker/staging/test-scheduler-stability-sample-contract.sh
bash docker/staging/test-scheduler-stability-accelerated-modalities.sh
bash docker/staging/test-staging-ops.sh
```

---

## Alteração de contrato (documentada)

- **Antes:** uma linha com campos separados por espaço (`amostra coleta: mem=… cpu=… host_mem=avail_kib=…`).
- **Depois:** corpo multi-linha na coleta; linha única apenas em logs via `stability_sample_fields_display_line`.
- **Parsing:** proibido `eval`; proibido split ingénuo em espaços para `host_mem`.

---

*Gerado no âmbito do PR #37. Segunda revisão do diff: contrato, OOM ROTATED, testes integrados em `test-staging-ops.sh`, sem alteração de Dockerfiles de produção.*