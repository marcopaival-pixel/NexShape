# PR #32 — Estabilidade scheduler e reciclagem queue

## Regressão CI (selftest `obteve 0`)

| Factor | Detalhe |
|--------|---------|
| **Parsing cmdline** | `while read -d ''` não funciona em **dash** (job `staging-guards`) nem em **BusyBox awk** com `RS='\0'`. |
| **Fixture `exe`** | Symlink dependia de `php` no host; job CI não instala PHP. |

**Correção:** `tr '\0' '\n'` + leitura linha a linha; stub `fixtures/stability-proc/bin/php` versionado.

## Causa raiz (falso FAIL em bba7944)

| Sintoma observado | Causa |
|-------------------|--------|
| `schedule_work_min/max=4` | `stability_count_artisan` usava `grep` na linha de comando (`ps args`), contando docker-init, shells do entrypoint e o PHP real. |
| `restart_delta=1` → FAIL | Qualquer incremento de `RestartCount` era tratado como reinício inesperado. |
| `unhealthy_services_max=1` | Transição breve do `queue` durante reciclagem `--max-time=3600` era indistinguível de falha persistente. |

**Hipótese confirmada:** reciclagem programada do worker queue (~1 h), com gap de heartbeat ~61 s (00:18:01 → 00:19:02 UTC), sem OOM.

## PR #34 — INCONCLUSIVE na VPS (coleta `NA` + `queue_heartbeat_gap_seconds=9999`)

| Sintoma | Causa raiz |
|---------|------------|
| `valid_samples=0`, `schedule_*=NA`, `collection_errors` = todas as amostras | `stability-count-artisan.sh` abortava com `ERR` quando outro PHP no scheduler (ex. `nexshape:worker-heartbeat`) não passava validação de `/proc/PID/exe`, mesmo o `schedule:work` real estando correto. |
| `queue_heartbeat_ts=NA` em todas as amostras | Leitura Redis sem prefixo Laravel (`{slug(APP_NAME)}_database_`); a chave lógica é `nexshape:worker:heartbeat:queue`, mas no Redis físico é prefixada. |
| `queue_heartbeat_gap_seconds=9999` + `unknown_restarts` | Sentinela `9999` quando amostras pós-reinício tinham `NA` (falha de coleta), confundida com indisponibilidade real do queue. |

**Correção PR #34:** validar `exe` só para processos que casam argv `artisan` + needle; `STABILITY_ARTISAN_NEEDLE` no `docker exec`; `stability_redis_prefix.py` + `SCAN` fallback; pré-voo `--preflight-only`; coluna `collection_fields_failed` em `samples.tsv`.

## PR #37 — Pré-voo e contrato da amostra

| Sintoma | Causa raiz |
|---------|------------|
| Pré-voo FALHA com `cpu=… (não inteiro)` e VPS saudável | `stability_collect_sample_fields` emitia **uma linha**; o pré-voo lia **um campo por linha** → `val` engolia todos os campos após `mem`. |

**Correção:** registos `campo=valor` por linha; `stability_validate_collected_sample` (inclui `host_mem` composto, pulse/storage, sentinelas); OOM `ROTATED` se a contagem dmesg diminuir. Detalhe: `docs/security/STAGING_AUDITORIA_PREVENTIVA.md` e `test-scheduler-stability-sample-contract.sh`.

## Correção

- Contagem de workers: `stability-count-artisan.sh` / `stability-thread-count.sh` via `/proc` (`comm`, `exe`, argv `\0`).
- Coleta contínua: `docker events` → `docker-events.jsonl` durante o teste.
- Análise: `stability_events.py` + `stability_analyze_run.py` (esperada / inesperada / desconhecida; janela de recuperação 120 s só para `queue`).
- Relatórios: campos novos em `summary.json` / `summary.txt` / `report.txt` (terminal via `tee`).

## Rebuild de imagens

**Não necessário** — alterações só em scripts/docs/testes administrativos. Manter `nexshape-production-php:alpine-fc9d812` e demais tags na VPS.

## Modalidades de duração

- **Rápido:** `bash docker/staging/test-scheduler-stability.sh 5 60`
- **Intermédio:** `… 30 60`
- **Completo (padrão / homologação):** `… 60 60` ou mais

Campos em `summary.json`: `modality`, `duration_min_requested`, `effective_duration_sec`, `homologation_complete_equivalent`, `queue_recycle_status` (`not_observed` se não houve reinício do queue na janela).

## VPS — actualização administrativa

```bash
cd /caminho/NexShape
git fetch origin
git checkout <SHA-merge-PR-32>
unset NEXSHAPE_STAGING_PROJECT COMPOSE_PROFILES
export NEXSHAPE_STABILITY_EVIDENCE=/root/nexshape-security/stability-scheduler-$(git rev-parse --short HEAD)
bash docker/staging/test-scheduler-stability.sh 60 60
test "$(jq -r .exit_code "$NEXSHAPE_STABILITY_EVIDENCE"/scheduler-stability-*/summary.json | tail -1)" -eq 0
```

Homologação **só** após este run real com PASS.

## Testes CI

- `bash docker/staging/test-scheduler-stability-selftest.sh`
- `bash docker/staging/test-stability-events-selftest.py`
- `bash docker/staging/test-scheduler-stability-docker.sh` (opcional se Docker + imagem local)

## Ficheiros alterados (PR)

- `docker/staging/scheduler-stability-lib.sh`
- `docker/staging/test-scheduler-stability.sh`
- `docker/staging/stability-count-artisan.sh` (novo)
- `docker/staging/stability-thread-count.sh` (novo)
- `docker/staging/stability_events.py` (novo)
- `docker/staging/stability_analyze_run.py` (novo)
- `docker/staging/test-scheduler-stability-selftest.sh`
- `docker/staging/test-stability-events-selftest.py` (novo)
- `docker/staging/test-scheduler-stability-docker.sh` (novo)
- `docker/staging/fixtures/stability-proc/*` (novo)
- `docker/staging/test-staging-ops.sh`
- `docs/VPS_SCHEDULER_ROLLOUT.md`, `docs/security/STAGING_HOMOLOGATION_PLAN.md`, este ficheiro