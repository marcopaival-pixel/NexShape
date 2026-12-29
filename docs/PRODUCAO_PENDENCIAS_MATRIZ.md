# Matriz — pendências e riscos residuais (produção NexShape)

Data de referência: 2026-12-28. **Parecer final:** [§ Parecer](#parecer).

Legenda validação: **L** = local/CI, **H** = homologação VPS, **P** = produção.

---

## Fase 1 — Build e infraestrutura

| ID | Pendência | Risco | Causa | Correção | Arquivos | Testes | Status | L / H / P | Risco residual |
|----|-----------|-------|-------|----------|----------|--------|--------|-----------|----------------|
| F1-01 | OOM no `npm run build` | Alto | Vite 6 pico RAM | `NODE_OPTIONS=--max-old-space-size=2048`; cache npm BuildKit | `docker/production/Dockerfile` | `compose config` OK | Concluída | L: config / H: pendente / P: pendente | VPS &lt; 4 GB pode falhar build local Coolify |
| F1-02 | Build lento / sem cache | Médio | npm/composer frios | `--mount=type=cache` npm e composer | `Dockerfile` | CI workflow | Concluída | L: GHA no push / H/P: opcional GHCR | Primeiro build ainda longo |
| F1-03 | Homologação VPS | Alto | Procedimento ausente | `docs/HOMOLOGACAO_VPS.md` | doc | — | Concluída (doc) | H: **pendente execução humana** | — |
| F1-04 | Build externo CI | Médio | Só build na VPS | `.github/workflows/docker-production.yml` | workflow | Não executado neste ambiente | Concluída | L: no próximo push main / H/P: configurar GHCR no Coolify | Secrets/registry |
| F1-05 | Requisitos infra | Baixo | Doc dispersa | `docs/PRODUCAO_REQUISITOS_INFRA.md` | doc | — | Concluída | — | — |

---

## Fase 2 — OPcache e releases

| ID | Pendência | Risco | Causa | Correção | Arquivos | Testes | Status | L / H / P | Risco residual |
|----|-----------|-------|-------|----------|----------|--------|--------|-----------|----------------|
| F2-01 | Código antigo após deploy | Alto | OPcache sem timestamp | Mantido `validate_timestamps=0`; comentário release | `99-nexshape.ini` | — | Concluída | H/P: recreate containers | Esquecer rebuild |
| F2-02 | Imagens não versionadas | Médio | Tags implícitas | `NEXSHAPE_IMAGE_TAG`, labels, `NEXSHAPE_BUILD_VERSION` | `compose`, `Dockerfile` | `compose config` OK | Concluída | H/P: definir tag SHA | — |
| F2-03 | Workers com imagem velha | Médio | Serviços independentes | Mesma `NEXSHAPE_PHP_IMAGE` em php/queue/scheduler/reverb + `pull_policy` | `compose` | — | Concluída | H/P: redeploy full stack | — |
| F2-04 | Rollback | Alto | Procedimento fraco | `HOMOLOGACAO_VPS.md` + `DOCKER_PRODUCAO_COOLIFY.md` | docs | — | Concluída (doc) | H/P: exercitar | Migrations irreversíveis |

---

## Fase 3 — Broadcasting / Reverb

| ID | Pendência | Risco | Causa | Correção | Arquivos | Testes | Status | L / H / P | Risco residual |
|----|-----------|-------|-------|----------|----------|--------|--------|-----------|----------------|
| F3-01 | `BROADCAST_CONNECTION=log` | Alto (chat) | Padrão seguro sem WS | Mapeamento + serviço `reverb` na stack | `compose`, `BROADCASTING_PRODUCAO.md` | — | Concluída infra | P: ativar env | Feature off até `reverb` |
| F3-02 | Echo web opcional | Baixo | Vite guard | Documentado | `BROADCASTING_PRODUCAO.md` | — | N/A | — | — |
| F3-03 | Android WSS/TLS | **Crítico** (chat prod) | Hardcode porta 8080, sem TLS | **Documentado bloqueador**; Reverb pronto na infra | Android VM + doc | — | Pendente app | P: NO-GO chat RT | Requer mudança Android |
| F3-04 | Proxy WSS Coolify | Alto | Reverb 8080 interno | Doc subdomínio + expose 8080 | docs | — | Pendente ops | H/P: configurar Traefik | — |

---

## Fase 4 — Asaas

| ID | Pendência | Risco | Causa | Correção | Arquivos | Testes | Status | L / H / P | Risco residual |
|----|-----------|-------|-------|----------|----------|--------|--------|-----------|----------------|
| F4-01 | Vars mortas `ASAAS_*` | Baixo | Legado .env | Removidas; doc BD | `.env.example`, `GATEWAY_ASAAS_PRODUCAO.md` | — | Concluída | — | — |
| F4-02 | Criptografia tokens | Médio | — | Já `encrypted` casts | Modelo existente | PHPUnit existente | N/A auditoria | — | Rotação `APP_KEY` |
| F4-03 | Settings globais | Médio | Schema | Documentado limite multi-tenant | doc | — | N/A | P: aceite negócio | Conta Asaas única |
| F4-04 | Webhook/idempotência | Alto se mal config | Secret vazio | Já rejeita prod; `updateOrCreate` | `AsaasService` | testes MP/commission CI | N/A código | H: webhook test | — |

---

## Fase 5 — Workers

| ID | Pendência | Risco | Causa | Correção | Arquivos | Testes | Status | L / H / P | Risco residual |
|----|-----------|-------|-------|----------|----------|--------|--------|-----------|----------------|
| F5-01 | Healthcheck ps/grep | Médio | Falso positivo | `nexshape:worker-heartbeat` + `worker-healthcheck` Redis | commands, entrypoint, compose | `WorkerHeartbeatCommandsTest` (role inválida) | Concluída | H: após 120s healthy | Worker preso com heartbeat OK |
| F5-02 | Redis down | Alto | Sem ping | Heartbeat falha → health → restart Coolify | commands | — | Concluída | H/P: simular | restart loops se Redis instável |
| F5-03 | Intervalo healthcheck | Baixo | Carga | 60s interval, TTL 120s | compose, `config/nexshape.php` | — | Concluída | — | — |

---

## Fase 6 — Validação

| ID | Verificação | Evidência | L | H | P |
|----|-------------|-----------|---|---|---|
| F6-01 | `docker compose config` | Exit 0 com secrets dummy | OK | Pendente | Pendente |
| F6-02 | `docker build` produção | Corrigido estágio `vendor` (exit 127) | **`docker build` php + nginx OK** (2026-12-28) | L: feito | H/P: `compose build` na VPS |
| F6-03 | `php artisan test` | **114 testes OK** (2026-12-28, incl. `WorkerHeartbeatCommandsTest`) | OK | — | — |
| F6-04 | Stack runtime integrada | — | **Não testado** | Pendente | Pendente |

---

## Parecer

### Bloqueadores críticos restantes

1. **F3-03** — Cliente Android não pronto para WSS/produção (chat tempo real).
2. **F3-04 / F6-04** — Reverb + proxy WSS não validados em homologação/produção.
3. **F6-04** — Stack completa (`compose up`) não exercitada localmente (secrets + BD). Build de imagem validado (`docker build`, ver F6-02).

### Não bloqueadores para API/painel/filas/pagamentos MP

- Stack HTTP, filas Redis, scheduler, Asaas via BD, SSO/Finance Hub via env — **infra preparada**, validação **H/P pendente**.

### Decisão

**GO CONDICIONAL**

- **GO** para deploy da stack principal (web, php, queue, scheduler, mysql, redis) após homologação VPS (F1-03, F6-04).
- **CONDICIONAL / NO-GO** para **chat em tempo real no Android** até F3-03 + F3-04 + `BROADCAST_CONNECTION=reverb` validados.
- **Não declarar GO pleno produção** até evidências **H** na matriz (checklist `HOMOLOGACAO_VPS.md`).

---

*Deploy definitivo não executado. Sem operações destrutivas em produção.*