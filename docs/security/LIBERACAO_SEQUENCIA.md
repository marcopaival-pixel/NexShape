# Sequência de liberação — ordem recomendada

Sem push/redeploy automático até o fim da Fase 1.

## Fase 1 — VPS (obrigatório)

1. SSH na Hostinger.
2. Verificar *Auto Deploy* no Coolify (**desligado** se quiser controle total).
3. Identificar `MYSQL_CONTAINER` e `MYSQL_VOLUME` (runbook §1).
4. Confirmar dados na base `projetoacademia` (ou `DB_DATABASE`).
5. Executar backup:

   ```bash
   export MYSQL_ROOT_PASSWORD='…'
   export BACKUP_ROOT=/root/backups/nexshape
   bash docker/mysql/scripts/backup-production.sh /caminho/docker
   ```

6. Arquivar `.sql.gz`, `.sha256` e `.meta.txt` (cópia off-box opcional).

## Fase 2 — Git (após autorização escrita)

1. Commit das alterações de segurança Docker (branch ou `main`).
2. **Se Auto Deploy ON:** push dispara Coolify — só após Fase 1.
3. **Se Auto Deploy OFF:** push → deploy manual no Coolify.

## Fase 3 — Coolify

| Modo | Ação |
|------|------|
| Build na VPS | Deploy Compose; build `php`, `web`, `mysql`, `redis` |
| GHCR | Definir `NEXSHAPE_*_IMAGE` com SHA do workflow + `NEXSHAPE_PULL_POLICY=always` |

## Fase 4 — Validação

1. Scanner **Strict** sem bloqueios.
2. Healthchecks verdes.
3. Login + `/up` + fila (opcional).
4. **Não** `migrate:fresh`.

## Rollback

[`../deploy/ROLLBACK.md`](../deploy/ROLLBACK.md) + dump da Fase 1.