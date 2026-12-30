# Incidente: OOM do Scheduler / Pulse — 2026-12-30

**Status:** corrigido em código (pendente validação ≥60 min na VPS homologação)  
**Commit referência do incidente:** `b661f9627586b8f5147d766c370810190accb91b`

## Resumo executivo

O container `scheduler` (`php artisan schedule:work`) disparava **`pulse:work` a cada minuto**. Esse comando é um **worker infinito** (`while (true)` em `Laravel\Pulse\Commands\WorkCommand`). Cada execução do scheduler criava um novo processo PHP que **não terminava**, acumulando dezenas de instâncias, ~4 GiB de RAM, >100 PIDs, swap esgotada e OOM Killer no MySQL.

Parar só o scheduler restaurou ~6 GiB RAM disponível — confirmando a causa.

## Causa raiz (evidência em código)

| Local | Linha (aprox.) | Problema |
|-------|----------------|----------|
| `backend/routes/console.php` | 33 | `Schedule::command('pulse:work')->everyMinute()` |
| `vendor/laravel/pulse/.../WorkCommand.php` | 45–67 | Loop infinito sem `--stop-when-empty` |
| `docker/compose.*.yaml` | `scheduler` | `schedule:work` correcto (1 instância) — conflito era **dentro** do schedule |
| `backend/config/pulse.php` | 84 | `PULSE_INGEST_DRIVER` default **`storage`** — não exige worker |

Não havia segundo `schedule:work` no Compose; a multiplicidade vinha de **filhos** `schedule:run` → `pulse:work` lançados a cada minuto.

### Arquitectura Pulse correcta

| `PULSE_INGEST_DRIVER` | Worker `pulse:work` | Scheduler |
|----------------------|---------------------|-----------|
| `storage` (default) | **Não** | Opcional `pulse:check --once` (comando finito) |
| `redis` | **Um** serviço Docker `pulse` (profile) | **Nunca** `pulse:work` |

## Inventário de tarefas agendadas (pós-correcção)

Definição canónica: `backend/app/Console/NexShapeSchedule.php`.

| Tarefa | Frequência | Overlap | onOneServer | Ambiente | Risco / notas |
|--------|------------|---------|-------------|----------|----------------|
| `system:monitor` | 1 min | 5 min mutex | não | todos | Alertas e-mail; tolera falha Redis no dedupe |
| `backup:clean` | diário 01:00 | 30 min | não | prod, staging | I/O disco |
| `backup:run` | diário 02:00 | 60 min | não | prod, staging | Carga BD; staging usa credenciais isoladas |
| `ai:credits-renew` | diário 00:01 | 15 min | não | todos | Créditos IA |
| `app:clean-unverified-users` | hora | 10 min | não | todos | DELETE users |
| `app:purge-old-logs` | 03:00 | 30 min | não | todos | DELETE logs |
| `ai:prune-orchestrator-logs` | seg 03:15 | 30 min | não | todos | Prune IA |
| `evolution:prune-*` (3) | semanal/mensal | 30–60 min | não | todos | Prune ficheiros/BD |
| `commissions:release-available` | hora | 10 min | não | todos | Financeiro — sandbox em staging (`MP_ACCESS_TOKEN` vazio) |
| `commissions:cleanup-orphans` | 04:15 | 15 min | não | todos | Limpeza |
| `pulse:check --once` | 5 min | 10 min | **sim** | todos se ingest=storage | Comando finito; **substitui** `pulse:work` agendado |

Workers **fora** do Schedule: `queue:work`, `schedule:work`, `reverb:start`, `pulse:work` (profile).

## Correcções implementadas

1. Removido `pulse:work` do schedule; políticas centralizadas em `NexShapeSchedule`.
2. Serviço Docker `pulse` com profile `pulse` (produção + staging).
3. Limites `deploy.resources` em overlays Compose (`docs/DOCKER_RESOURCE_LIMITS.md`).
4. Entrypoint: SIGTERM encerra heartbeat auxiliar; suporte `pulse:work` como worker long-lived.
5. Testes PHPUnit `ScheduleArchitectureTest`, `StagingSchedulerIsolationTest`.
6. Script coleta 60 min com critérios automáticos PASS/FAIL/INCONCLUSIVE/INTERRUPTED: `docker/staging/test-scheduler-stability.sh` (PR #27 — `scheduler-stability-lib.sh`).

## Procedimento VPS (actualização)

Ver `docs/VPS_SCHEDULER_ROLLOUT.md`. **Não** reactivar imagem com `pulse:work` no schedule.

## Rollback

**Não** reactivar imagem com `pulse:work` agendado. Se a nova versão falhar: **`docker compose stop scheduler`** e manter php/queue/mysql/redis/nginx.

1. Restaurar `.env.staging` de backup; volumes e imagens antigas **preservados** (sem prune).
2. Repor tags anteriores só se comprovado schedule seguro; caso contrário scheduler permanece parado.
3. Ver `docs/VPS_SCHEDULER_ROLLOUT.md` e `docs/incidents/MYSQL_POST_OOM_RECOVERY.md`.

## Critérios de fecho na VPS

- [ ] Scheduler estável ≥60 min (`test-scheduler-stability.sh`)
- [ ] RAM scheduler < 400 MiB, PIDs < 32
- [ ] 0–1 processos `pulse:work` (0 com ingest storage)
- [ ] MySQL sem reinícios OOM
- [ ] Healthchecks verdes (php, queue, reverb, mysql, redis)

## Pendente

Validação em produção **não** iniciada (restricção explícita). Homologação real obrigatória antes de GO produção.