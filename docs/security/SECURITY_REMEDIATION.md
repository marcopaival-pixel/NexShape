# Plano de remediação — bloqueio Coolify (MySQL + Redis)

## Objetivo

Desbloquear deploy **sem** relaxar política **Strict**, **sem** perda de dados, **sem** trocar MySQL 8.4 LTS e **sem** trocar Redis 7 / protocolo Laravel.

## Implementado (repositório)

| Artefato | Mudança |
|----------|---------|
| `docker/mysql/Dockerfile.production` | Imagem MySQL endurecida |
| `docker/production/redis/Dockerfile` | Imagem Redis 7 Alpine + `apk upgrade` (stable 3.22) |
| `docker/production/Dockerfile` | PHP digest + `apt upgrade` + purge `-dev`; Web **nginx stable-alpine 3.24** + `apk upgrade` |
| `backend/composer.lock` | Laravel **11.57.2**, Symfony **7.4.27**, Guzzle/jmespath/dompdf/phpseclib corrigidos |
| `docker/compose.production.yaml` | `mysql`/`redis` build + `PHP_CLI_BASE_DIGEST` / `PHP_FPM_BASE_DIGEST` / `NGINX_BASE_DIGEST` (`platform: linux/amd64`) |
| `docker/mysql/scripts/export_vuln_matrix.py` | Regenera matriz a partir do JSON Coolify |
| `docs/security/REDIS_REMEDIATION.md` | Evidências Trivy/Grype e runbook Redis |

## Procedimento obrigatório antes de produção

**Runbook completo (comandos VPS, checksum, restore isolado, webhook, gate Composer/Redis):**  
[PRODUCAO_BACKUP_E_LIBERACAO.md](./PRODUCAO_BACKUP_E_LIBERACAO.md)

Resumo:

1. Backup lógico com `--single-transaction`, `--routines`, `--triggers`, `--events`, compactado **fora do container**, checksum SHA-256 e registo de evidência.
2. Validar integridade (`gzip -t`, tamanho, opcional restore em container de teste).
3. **Nunca** executar: `docker compose down -v`, `volume prune`, `migrate:fresh`, downgrade MySQL.

> Backup **não** é considerado concluído sem ficheiro no host + checksum validado + checklist preenchido na VPS.

## Deploy no Coolify (próximo passo)

1. Push da branch com as alterações (após aprovação).
2. Definir `NEXSHAPE_IMAGE_TAG` (ex.: SHA curto do commit).
3. Rebuild do recurso Compose — Coolify deve buildar **`mysql`**, **`redis`**, `php` e `web`.
4. Aguardar scanner **Strict** — confirmar **0 críticas/altas** em `mysql` e `nexshape-production-redis`.
5. Smoke test: healthchecks verdes, login, fila, scheduler.

## Rollback

Ver `docs/deploy/ROLLBACK.md`.

- Reverter commit ou fixar imagem anterior em `NEXSHAPE_MYSQL_IMAGE`.
- **Não** apagar volume `nexshape-mysql`.
- Se necessário, restaurar dump SQL.

## Exceções

Nenhuma exceção solicitada. Windows-only CVEs tratadas por remoção da superfície (gosu rebuild + sem mysql-shell).

## Evidências anexas

- JSON Coolify: `docs/nex-shapemain-eteqmce5vtxizh13kg21blwc-vulnerabilities-2026-12-29.json`
- Auditoria: `DOCKER_SECURITY_AUDIT.md`