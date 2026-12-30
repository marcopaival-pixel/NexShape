# Inicialização dos scripts de homologação (staging ops)

## Causa raiz (PR #31)

`staging-ops.sh` exportava `NEXSHAPE_STAGING_PROJECT` antes de carregar `staging-guards.sh`. A função `reject_shell_env_overrides` tratava essa variável (e outras da allowlist) como override malicioso no shell, mesmo quando o valor vinha do próprio script — produzindo falso positivo em `validate-config` na VPS.

## Correção

1. **`staging_snapshot_external_shell_guard_vars`** — no arranque do entrypoint, regista quais variáveis de `STAGING_GUARD_VARS` já estavam exportadas no processo de entrada.
2. **`staging_admin_entry_init`** — snapshot, fixa `STAGING_COMPOSE_PROJECT_NAME` / `PROJECT_NAME`, faz `unset NEXSHAPE_STAGING_PROJECT` (o projeto não depende de export interno dessa variável).
3. **`reject_shell_env_overrides`** — falha apenas com base no snapshot (ambiente externo), não em exports legítimos posteriores.
4. **`staging_admin_build_compose_cmd`** — wrapper em `staging-compose-lib.sh` para `docker compose -p` com `STAGING_COMPOSE_PROJECT_NAME`.

## Entrypoints auditados

| Script | Usa `staging_admin_entry_init` |
|--------|----------------------------------|
| `docker/staging/staging-ops.sh` | Sim |
| `docker/staging/staging-rollback-homolog-https.sh` | Sim |
| `docker/staging/test-scheduler-stability.sh` | Sim |
| `docker/staging/staging-ingress.sh` | Não (Traefik/rede; sem guards Compose) |
| `docker/staging/staging-proxy-network-reconcile.sh` | Não |
| Testes que fazem `source staging-guards.sh` | Snapshot lazy em `require_staging_guards` |

## Validação na VPS (após merge, sem rebuild de imagens)

```bash
cd /caminho/para/NexShape
git pull   # branch com PR #31 mergeado

unset NEXSHAPE_STAGING_PROJECT
unset COMPOSE_PROFILES

bash docker/staging/staging-ops.sh validate-config
echo "CONFIG VALIDATION EXIT CODE: $?"
```

Esperado: mensagem `PASS: validate-config` e exit code `0`, com `docker/.env.staging` canónico e imagens já presentes (`alpine-fc9d812`, `web:fc9d812`, `mysql/redis:c197221`).

Regressão local / CI:

```bash
bash docker/staging/test-staging-ops.sh
```

## O que não muda

- Política Strict, guards e allowlist de imagens.
- `docker/.env.staging` como único env file autorizado.
- Overlays obrigatórios: base + `network-internal` + `resource-limits` (ingress só com `NEXSHAPE_STAGING_INGRESS=1`).
- Nenhuma reconstrução de imagem PHP/Nginx/MySQL/Redis.