# Status — NexShape infra / segurança Docker

Última atualização: **2026-12-28** (horário local)

## Deploy produção (Coolify)

| Item | Estado |
|------|--------|
| Build PHP/Web (commit `922ca02`) | Relato: passou Dockerfile/Composer |
| Scanner Strict | **Bloqueado** — 118 CVEs em `mysql:8.4` |
| Remediação MySQL no repo | **Implementada** (script backup + CI GHCR mysql) |
| Backup produção | **Pendente** — operador na VPS |
| Teste em VPS Hostinger | **Pendente** (após aprovação) |

## Validação local (2026-12-28)

| Teste | Resultado |
|-------|-----------|
| Build `docker/mysql/Dockerfile.production` | OK |
| Trivy imagem endurecida (HIGH/CRITICAL/MEDIUM) | 0 achados |
| MySQL init + restart (volume de teste) | OK |
| Build `php-runtime` / `nginx-runtime` | OK |

## Próximas ações (operador)

1. Executar runbook VPS: [security/PRODUCAO_BACKUP_E_LIBERACAO.md](./security/PRODUCAO_BACKUP_E_LIBERACAO.md) (evidência obrigatória).
2. Revisar gate app/Redis: [security/PRE_LIBERACAO_DEPENDENCIAS.md](./security/PRE_LIBERACAO_DEPENDENCIAS.md).
3. Confirmar *Auto Deploy* no Coolify antes de qualquer `push` em `main`.
4. Aprovar commit/push e redeploy manual ou controlado.
5. Confirmar scanner Strict verde + smoke tests em produção.

## Mensagem de commit sugerida

```
fix(docker): endurecer imagem MySQL 8.4 para scanner Coolify Strict

Recompila gosu com Go 1.26.12, aplica microdnf update, remove mysql-shell
não utilizado pelo Laravel e builda mysql via docker/mysql/Dockerfile.production.
Preserva volume e credenciais; documenta auditoria e rollback.
```