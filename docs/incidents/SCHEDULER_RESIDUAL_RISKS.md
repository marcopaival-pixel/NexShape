# Riscos residuais — Scheduler / homologação (PR #27)

## Resumo

O incidente de `pulse:work` agendado foi corrigido em código; o fecho operacional depende do teste `test-scheduler-stability.sh` ≥60 min na VPS com exit `0` (PASS).

## Riscos técnicos

| ID | Risco | Mitigação actual | Nota |
|----|-------|------------------|------|
| R1 | Mutex `withoutOverlapping` não limita duração do comando | Inventário em `SCHEDULER_TASK_TIMEOUTS.md`; `set_time_limit` em `system:monitor` | Tarefas longas (`backup:run`, prune fotos) podem sobrepor após TTL do mutex |
| R2 | Soma dos limites Docker (≈7 GiB) > RAM útil do host | Matriz em `DOCKER_RESOURCE_LIMITS.md`; limites são tecto, não pré-alocação | Picos simultâneos + Coolify/Traefik podem pressionar swap |
| R3 | `commissions:*` / `ai:credits-renew` em staging | `MP_ACCESS_TOKEN` vazio **não** basta sozinho — guards de env + testes PHPUnit | Testar com dados sintéticos quando necessário |
| R4 | `backup:run` em staging | Credenciais e disco isolados; agendar janela fora do teste 60 min | Monitorizar I/O na VPS |
| R5 | Ingress HTTPS activado sem revisão | `NEXSHAPE_STAGING_INGRESS` só manual; rollback documentado | Não activar durante rollout scheduler |
| R6 | Imagem antiga com schedule bugado | Rollback mantém scheduler parado por defeito | `NEXSHAPE_STAGING_ROLLBACK_SCHEDULER_SAFE=1` só após `schedule:list` limpo |
| R7 | OOM histórico vs delta em dmesg | Teste usa baseline no início + delta | Sem acesso a dmesg → INCONCLUSIVE |
| R8 | Pulse `redis` em produção | Profile Docker dedicado; proibido no Schedule | Homologação default `storage` |

## Critérios de aceitação VPS

Ver `test-scheduler-stability.sh` + `report.txt` no directório de evidência:

- PASS: exit `0`
- FAIL / INCONCLUSIVE / INTERRUPTED: **não** encerram o incidente

## Referências

- `docs/VPS_SCHEDULER_ROLLOUT.md`
- `docs/security/STAGING_HOMOLOGATION_PLAN.md` (C9)
- `docs/incidents/SCHEDULER_OOM_2026-12-30.md`