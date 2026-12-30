# Mutex vs timeout — tarefas agendadas NexShape

## Semântica `withoutOverlapping($minutos)`

No Laravel 12, `withoutOverlapping` define o **TTL do mutex** (cache lock), **não** um timeout de execução do comando.

| Cenário | Comportamento |
|---------|----------------|
| Tarefa ainda a correr quando o mutex expira | Nova instância **pode** arrancar → concorrência possível após `$minutos` |
| Tarefa bloqueada em I/O externo | Mutex expira; outra instância inicia; **ambas** podem ficar activas |
| `schedule:work` único | Só dispara um `schedule:run` por tick; overlap depende da duração vs intervalo |

**Mitigação:** mutex curto em tarefas frequentes (`system:monitor` → 5 min) + `set_time_limit` nos comandos críticos.

## Timeouts reais aplicados

| Tarefa | Mecanismo | Limite |
|--------|-----------|--------|
| `system:monitor` | `set_time_limit(110)` no comando | ~110 s CPU/wall |
| Chamadas HTTP (smoke manual) | `Http::timeout(15)` | 15 s |
| `pulse:check --once` | flag `--once` (loop único) | ~1 s ingest típico |

## Riscos residuais (sem timeout Symfony no Schedule)

| Tarefa | Frequência | Risco | Mutex | Notas |
|--------|------------|-------|-------|-------|
| `backup:run` | diário | I/O longo | 60 min | Spatie; monitorizar duração na VPS |
| `backup:clean` | diário | médio | 30 min | |
| `evolution:prune-photos` | mensal | alto | 60 min | muitos ficheiros |
| `commissions:release-available` | hora | BD + regras financeiras | 10 min | staging sem MP token |
| `ai:credits-renew` | diário | BD | 15 min | |
| Jobs disparados por `system:monitor` | 1 min | fila | N/A | `QueueHeartbeatJob` — falha Redis não bloqueia comando |

## MySQL / Redis indisponível

| Tarefa | MySQL down | Redis down |
|--------|------------|------------|
| `system:monitor` | alerta; sem loop de processos | dedupe/alerta falha graciosamente |
| Mutex `withoutOverlapping` | lock pode falhar open | depende `CACHE_STORE`; redis down → overlap menos efectivo |
| `pulse:check --once` | falha rápida | ingest pode falhar; comando termina com `--once` |
| `pulse:work` (serviço dedicado) | digest falha | necessário para ingest redis |

Documento vinculado: `docs/incidents/SCHEDULER_OOM_2026-12-30.md`.