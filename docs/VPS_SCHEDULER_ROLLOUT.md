# Procedimento VPS — correção Scheduler / Pulse (PR #26 → hardening PR #27)

**Não activar ingress HTTPS** durante este rollout (correcção do scheduler). Manter `NEXSHAPE_STAGING_INGRESS` desligado.

**Incidente não encerrado** até `test-scheduler-stability.sh` ≥60 min com exit 0.

## Stack Compose obrigatória (staging-1)

Ordem fixa (igual `docker/staging/staging-compose-lib.sh`):

```text
-f docker/compose.staging.yaml
-f docker/compose.staging.network-internal.yaml   # obrigatório
-f docker/compose.staging.resource-limits.yaml    # obrigatório
--env-file docker/.env.staging
# + compose.staging.ingress.yaml SOMENTE se NEXSHAPE_STAGING_INGRESS=1 (não usar neste rollout)
```

Atalho: `bash docker/staging/staging-ops.sh status|validate|init` já inclui os três primeiros ficheiros.

## 1. Build imagens imutáveis (VPS — homolog HTTPS preservado)

Na raiz do repositório **após merge** do PR #26:

```bash
cd /caminho/NexShape
git fetch && git checkout <SHA-merge>
export CODE_SHA="$(git rev-parse --short HEAD)"   # ex. 0bfc4c0

# Mesma chave pública Reverb / Vite que homolog actual
export VITE_REVERB_APP_KEY="$(grep '^REVERB_APP_KEY=' docker/.env.staging | cut -d= -f2-)"
export VITE_REVERB_HOST=homolog-nexshape.paivatech.com.br
export VITE_REVERB_PORT=443
export VITE_REVERB_SCHEME=https

export NEXSHAPE_BUILD_VERSION="${CODE_SHA}"
bash docker/staging/build-staging-homolog-images.sh
```

Tags criadas (**não sobrescrevem** tags antigas na máquina):

- `nexshape-production-php:alpine-${CODE_SHA}`
- `nexshape-production-web:${CODE_SHA}`

Validação paridade manifests / Reverb:

```bash
bash docker/staging/validate-staging-homolog-build.sh \
  "nexshape-production-php:alpine-${CODE_SHA}" \
  "nexshape-production-web:${CODE_SHA}"
```

Allowlist guards: `nexshape-production-php:alpine-fc9d812`, `nexshape-production-web:fc9d812` (commit `fc9d8122c164809c917643e04b6d0360e6171427`, build imutável pós-#28) e tags históricas (`alpine-0bfc4c0`, …) em `validate-compose-config.py`.

## 2. Actualizar `.env.staging`

```bash
cp -a docker/.env.staging "docker/.env.staging.bak.$(date +%Y%m%d%H%M)"
```

Editar:

```env
NEXSHAPE_PHP_IMAGE=nexshape-production-php:alpine-CODE_SHA
NEXSHAPE_WEB_IMAGE=nexshape-production-web:CODE_SHA
PULSE_INGEST_DRIVER=storage
NEXSHAPE_PULSE_WORKER_ENABLED=false
```

Manter `VITE_*` / `REVERB_*` / `TRUSTED_PROXIES` HTTPS já validados — **não** alterar chave Reverb.

## 3. Deploy scheduler fix (sem ingress)

```bash
# Alívio se OOM activo
bash docker/staging/staging-ops.sh status
docker compose -p nexshape-staging-1 -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  -f docker/compose.staging.resource-limits.yaml \
  --env-file docker/.env.staging stop scheduler

export NEXSHAPE_STAGING_INGRESS=0
bash docker/staging/staging-ops.sh validate-config

bash docker/staging/staging-ops.sh init   # ou up -d se stack já existir
# up explícito:
docker compose -p nexshape-staging-1 \
  -f docker/compose.staging.yaml \
  -f docker/compose.staging.network-internal.yaml \
  -f docker/compose.staging.resource-limits.yaml \
  --env-file docker/.env.staging up -d
```

**Não** `COMPOSE_PROFILES=pulse` com ingest `storage`.

## 4. Validação funcional

```bash
docker compose ... exec scheduler php artisan schedule:list | grep -i pulse
# esperado: pulse:check --once (ou vazio se PULSE_ENABLED=false); NUNCA pulse:work

bash docker/staging/staging-ops.sh validate

SCHED="$(docker compose ... ps -q scheduler)"
bash docker/staging/validate-docker-hostconfig.sh "$SCHED" 64 512
```

## 5. Estabilidade 60 min (obrigatório)

**PR #32 (scripts apenas):** não exige rebuild de `fc9d812` — actualizar scripts/admin na VPS com `git pull` no commit do PR e reexecutar o teste. A contagem `schedule:work` usa `/proc` (só o processo `php` real, não wrappers do entrypoint). Reinícios do serviço `queue` por `--max-time=3600` são classificados como reciclagem esperada quando há eventos `die`/`start`, exit 0, sem OOM e recuperação ≤120 s; caso contrário o veredito é FAIL ou INCONCLUSIVE.

Modalidades (1.º argumento = minutos, 2.º = intervalo em segundos; padrão `60 60`):

| Minutos | Modalidade | Homologação completa |
|--------:|------------|----------------------|
| 5 | rápido (smoke) | não |
| 30 | intermédio | não |
| ≥60 | completo (padrão) | sim, se `homologation_complete_equivalent=true` no `summary.json` |

Reciclagem `queue` por `--max-time=3600`: se não houver reinício na janela, `queue_recycle_status=not_observed` (não é falha). A classificação da reciclagem é validada em CI com `test-scheduler-stability-queue-recycle-docker.sh` (`--max-time=8` só no container de teste).

```bash
cd /caminho/NexShape
git fetch origin && git checkout <SHA-PR-32>
export NEXSHAPE_STABILITY_EVIDENCE=/root/nexshape-security/stability-scheduler-CODE_SHA
# Homologação incidente (obrigatório):
bash docker/staging/test-scheduler-stability.sh 60 60
# Smoke / intermédio (não encerra incidente):
# bash docker/staging/test-scheduler-stability.sh 5 60
# bash docker/staging/test-scheduler-stability.sh 30 60
echo $?   # deve ser 0 no run de 60 min
```

Critérios automáticos: `report.txt`, `summary.json`, `samples.tsv`, `docker-events.jsonl`, `health.jsonl`, `heartbeat.jsonl` e `restart-analysis.json` no directório de evidência.

| Veredito | Exit | Significado |
|----------|------|-------------|
| PASS | 0 | Homologação de estabilidade aprovada |
| FAIL | 1 | Critério violado (processos, OOM, health, limites, …) |
| INTERRUPTED | 2 | Teste interrompido — **nunca** aprovar |
| INCONCLUSIVE | 3 | Coleta incompleta ou dmesg indisponível |

Selftest local/CI: `bash docker/staging/test-scheduler-stability-selftest.sh` e `bash docker/staging/test-scheduler-stability-docker.sh` (Docker opcional).

MySQL pós-OOM: `docs/incidents/MYSQL_POST_OOM_RECOVERY.md`.

## 6. Rollback seguro

**Proibido** voltar a imagem com `pulse:work` no `routes/console.php` / schedule antigo.

1. `docker compose ... stop scheduler` — deixa php/queue/mysql/redis/nginx/reverb healthy.
2. Restaurar `.env.staging` do backup (`NEXSHAPE_STAGING_ENV_ROLLBACK` em `staging-rollback-homolog-https.sh` se aplicável).
3. Repor tags **anteriores** na allowlist (ex. `alpine-staging-https-1`) **somente** se essa imagem **já não** contiver o schedule bugado — preferir manter scheduler **parado** até nova build corrigida.
4. **Não** `docker volume rm`, **não** `docker image prune`, **não** apagar backups.

## 7. Produção (Coolify)

Não executar neste PR. Quando autorizado: `compose.production.yaml` + `compose.resource-limits.yaml`; mesmas variáveis Pulse; monitorização 60 min.

## Referências

- RCA: `docs/incidents/SCHEDULER_OOM_2026-12-30.md`
- Mutex vs timeout: `docs/incidents/SCHEDULER_TASK_TIMEOUTS.md`
- Limites: `docs/DOCKER_RESOURCE_LIMITS.md`